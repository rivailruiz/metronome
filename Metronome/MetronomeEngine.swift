import Foundation
import AVFoundation

// MARK: - Beat Clock (separate observable to avoid re-rendering unrelated views)

final class BeatClock: ObservableObject {
    @Published var currentBeat: Int = 0
}

// MARK: - Metronome Engine

final class MetronomeEngine: ObservableObject {

    // MARK: Published state (main thread only)
    @Published var bpm: Double = 120 {
        didSet {
            if bpm < 40 { bpm = 40; return }
            if bpm > 220 { bpm = 220; return }
            // No reschedule — beatInterval is computed live, change takes effect on next beat
        }
    }
    @Published var beatsPerMeasure: Int = 4 {
        didSet {
            if beatsPerMeasure < 1 { beatsPerMeasure = 1; return }
            if beatsPerMeasure > 12 { beatsPerMeasure = 12; return }
            audioBeats = beatsPerMeasure
            if audioBeat >= beatsPerMeasure { audioBeat = 0 }
        }
    }
    @Published var isPlaying: Bool = false

    // Beat state lives in its own object — only views that need it will re-render
    let beatClock = BeatClock()

    // MARK: Private audio
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var accentBuffer: AVAudioPCMBuffer?
    private var normalBuffer: AVAudioPCMBuffer?
    private var useSystemSounds = false

    // MARK: Scheduling
    private var nextBeatTime: AVAudioTime?
    private var beatTimer: DispatchSourceTimer?
    private let beatQueue = DispatchQueue(label: "com.metronome.beat", qos: .userInteractive)

    // Thread-safe copies used only on the audio thread — avoids races with @Published vars
    private var audioPlaying: Bool = false
    private var audioBeat: Int = 0
    private var audioBeats: Int = 4

    // Cached mach timebase — never changes, no need to query every beat
    private let timebaseInfo: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()


    // MARK: Init
    init() {
        setupAudio()
    }

    deinit {
        stop()
        audioEngine?.stop()
    }

    // MARK: - Audio Setup

    private func setupAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()

            engine.attach(player)

            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            engine.connect(player, to: engine.mainMixerNode, format: format)

            accentBuffer = makeClickBuffer(sampleRate: 44100, frequency: 1800, duration: 0.045, amplitude: 0.95)
            normalBuffer = makeClickBuffer(sampleRate: 44100, frequency: 1200, duration: 0.030, amplitude: 0.65)

            try engine.start()

            self.audioEngine = engine
            self.playerNode = player

        } catch {
            useSystemSounds = true
        }
    }

    private func makeClickBuffer(
        sampleRate: Double,
        frequency: Double,
        duration: Double,
        amplitude: Float
    ) -> AVAudioPCMBuffer? {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
        buffer.frameLength = frameCount

        let channelData = buffer.floatChannelData![0]
        let twoPi = 2.0 * Double.pi

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let envelope = Float(exp(-t * 60.0))
            channelData[i] = Float(sin(twoPi * frequency * t)) * envelope * amplitude
        }
        return buffer
    }

    // MARK: - BPM: silent update during slider drag, commit on drag end

    /// Updates BPM during slider drag — no audio restart needed.
    func updateBPMSilent(_ value: Double) {
        let clamped = min(220, max(40, value.rounded()))
        if bpm != clamped { bpm = clamped }
    }

    func commitBPMChange() {
        // No-op: BPM change takes effect on next beat automatically
    }

    // MARK: - Playback Control

    func togglePlayback() {
        if isPlaying { stop() } else { play() }
    }

    private func play() {
        guard !isPlaying else { return }
        audioBeat = 0
        audioBeats = beatsPerMeasure
        audioPlaying = true
        beatClock.currentBeat = 0
        isPlaying = true
        playerNode?.play()
        scheduleNextBeat(isFirst: true)
    }

    func stop() {
        audioPlaying = false
        isPlaying = false
        beatTimer?.cancel()
        beatTimer = nil
        playerNode?.stop()
        playerNode?.reset()
        playerNode?.play()
        audioBeat = 0
        DispatchQueue.main.async { self.beatClock.currentBeat = 0 }
    }

    // MARK: - Beat Scheduling

    private var beatInterval: Double { 60.0 / bpm }

    private func scheduleNextBeat(isFirst: Bool = false) {
        guard audioPlaying else { return }

        let interval = beatInterval
        let beat = audioBeat

        if useSystemSounds {
            scheduleWithTimer()
            return
        }

        guard let player = playerNode,
              let engine = audioEngine,
              engine.isRunning else { return }

        let buffer = (beat == 0) ? accentBuffer : normalBuffer
        guard let buffer else { return }

        if isFirst {
            let startTime = AVAudioTime(hostTime: mach_absolute_time() + nanosecondsToHostTime(50_000_000))
            player.scheduleBuffer(buffer, at: startTime, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.onBeatCompleted()
            }
            nextBeatTime = startTime.offset(seconds: interval, timebaseInfo: timebaseInfo)
        } else {
            guard let scheduled = nextBeatTime else { return }
            player.scheduleBuffer(buffer, at: scheduled, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.onBeatCompleted()
            }
            nextBeatTime = scheduled.offset(seconds: interval, timebaseInfo: timebaseInfo)
        }
    }

    private func onBeatCompleted() {
        guard audioPlaying else { return }

        audioBeat = (audioBeat + 1) % audioBeats
        let beatToPublish = audioBeat

        DispatchQueue.main.async {
            self.beatClock.currentBeat = beatToPublish
        }

        scheduleNextBeat()
    }

    private func reschedule() {
        guard isPlaying else { return }
        audioBeat = 0
        audioBeats = beatsPerMeasure
        playerNode?.stop()
        playerNode?.reset()
        playerNode?.play()
        nextBeatTime = nil
        beatClock.currentBeat = 0
        scheduleNextBeat(isFirst: true)
    }

    // MARK: - Timer-based fallback

    private func scheduleWithTimer() {
        beatTimer?.cancel()
        let interval = beatInterval
        let timer = DispatchSource.makeTimerSource(queue: beatQueue)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            guard let self, self.audioPlaying else { return }
            self.playSystemTick(isAccent: self.audioBeat == 0)
            self.audioBeat = (self.audioBeat + 1) % self.audioBeats
            let beat = self.audioBeat
            DispatchQueue.main.async {
                self.beatClock.currentBeat = beat
            }
        }
        timer.resume()
        beatTimer = timer
    }

    private func playSystemTick(isAccent: Bool) {
        let soundID: SystemSoundID = isAccent ? 1057 : 1104
        AudioServicesPlaySystemSound(soundID)
    }

    // MARK: - Helpers (using cached timebase)

    private func nanosecondsToHostTime(_ ns: UInt64) -> UInt64 {
        ns * UInt64(timebaseInfo.denom) / UInt64(timebaseInfo.numer)
    }
}

// MARK: - AVAudioTime offset helper

private extension AVAudioTime {
    func offset(seconds: Double, timebaseInfo: mach_timebase_info_data_t) -> AVAudioTime {
        let nanos = UInt64(seconds * 1_000_000_000)
        let ticks = nanos * UInt64(timebaseInfo.denom) / UInt64(timebaseInfo.numer)
        return AVAudioTime(hostTime: hostTime + ticks)
    }
}

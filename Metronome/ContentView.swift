import SwiftUI

// MARK: - Root Content View

struct ContentView: View {
    @StateObject private var engine = MetronomeEngine()
    @StateObject private var themeManager = ThemeManager()

    var body: some View {
        MetronomeView()
            .environmentObject(engine)
            .environmentObject(engine.beatClock)
            .environmentObject(themeManager)
    }
}

// MARK: - Main Metronome View

struct MetronomeView: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var themeManager: ThemeManager

    var colors: ThemeColors { themeManager.colors }

    var body: some View {
        ZStack {
            // Full-bleed background
            colors.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Theme switcher pill — top right
                HStack {
                    Spacer()
                    ThemeSwitcherButton()
                        .padding(.trailing, 24)
                        .padding(.top, 8)
                }

                Spacer(minLength: 0)

                // ---- BPM Display ----
                BPMDisplayView()
                    .padding(.bottom, 52)

                // ---- BPM Slider Row ----
                BPMSliderRow()
                    .padding(.horizontal, 36)
                    .padding(.bottom, 64)

                // ---- Play / Pause ----
                PlayPauseButton()
                    .padding(.bottom, 40)

                // ---- Time Signature Row ----
                TimeSignatureRow()

                Spacer()
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Theme Switcher Button

struct ThemeSwitcherButton: View {
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) {
                themeManager.cycle()
            }
        } label: {
            HStack(spacing: 8) {
                ForEach(AppTheme.allCases) { theme in
                    Circle()
                        .fill(theme.colors.bpmNumber)
                        .frame(width: theme == themeManager.currentTheme ? 8 : 6,
                               height: theme == themeManager.currentTheme ? 8 : 6)
                        .opacity(theme == themeManager.currentTheme ? 1.0 : 0.4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .strokeBorder(themeManager.colors.buttonBorder.opacity(0.3), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - BPM Display

struct BPMDisplayView: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var beatClock: BeatClock
    @EnvironmentObject var themeManager: ThemeManager

    @State private var pulsed = false

    var body: some View {
        VStack(spacing: 10) {
            Text("\(Int(engine.bpm))")
                .font(.custom("SFCompactDisplay-Thin", size: 140)
                    .monospacedDigit())
                .foregroundColor(themeManager.colors.bpmNumber)
                .scaleEffect(pulsed ? 1.04 : 1.0)
                .animation(.spring(response: 0.12, dampingFraction: 0.5), value: pulsed)
                .onChange(of: beatClock.currentBeat, perform: { _ in
                    guard engine.isPlaying else { return }
                    pulsed = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        pulsed = false
                    }
                })

            Text("BPM")
                .font(.system(size: 12, weight: .semibold, design: .default))
                .kerning(6)
                .foregroundColor(themeManager.colors.labelText)
        }
    }
}

// MARK: - BPM Slider Row

struct BPMSliderRow: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        HStack(spacing: 20) {
            // Minus button
            StepButton(symbol: "minus") {
                engine.bpm -= 1
            }

            // Custom slider
            BPMSlider(range: 40...220)
                .frame(height: 20)

            // Plus button
            StepButton(symbol: "plus") {
                engine.bpm += 1
            }
        }
    }
}

// MARK: - Custom BPM Slider

struct BPMSlider: View {
    let range: ClosedRange<Double>
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var themeManager: ThemeManager

    @State private var isDragging = false

    private func fraction(in width: CGFloat) -> CGFloat {
        CGFloat((engine.bpm - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let thumbX = fraction(in: w) * w

            ZStack(alignment: .leading) {
                // Track background
                RoundedRectangle(cornerRadius: 1)
                    .fill(themeManager.colors.sliderTrack.opacity(0.45))
                    .frame(height: 2)

                // Filled portion
                RoundedRectangle(cornerRadius: 1)
                    .fill(themeManager.colors.sliderThumb.opacity(0.7))
                    .frame(width: max(0, thumbX), height: 2)

                // Thumb
                Circle()
                    .fill(themeManager.colors.sliderThumb)
                    .frame(width: isDragging ? 14 : 11, height: isDragging ? 14 : 11)
                    .shadow(color: themeManager.colors.sliderThumb.opacity(0.3),
                            radius: isDragging ? 4 : 2)
                    .offset(x: max(0, thumbX - (isDragging ? 7 : 5.5)))
                    .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isDragging)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        let clamped = min(max(0, drag.location.x), w)
                        let newFraction = Double(clamped / w)
                        let newValue = (range.lowerBound + newFraction * (range.upperBound - range.lowerBound)).rounded()
                        engine.updateBPMSilent(newValue)
                    }
                    .onEnded { _ in
                        isDragging = false
                        engine.commitBPMChange()
                    }
            )
        }
    }
}

// MARK: - Repeat Action Timer (class to avoid struct capture issues)

final class RepeatActionTimer {
    private var timer: Timer?
    private(set) var longPressTriggered = false

    func start(delay: TimeInterval, interval: TimeInterval, action: @escaping () -> Void) {
        longPressTriggered = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.longPressTriggered = true
            self.timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
                action()
            }
        }
    }

    /// Stops the timer. Returns true if long press had already triggered (caller should not fire tap).
    func stop() -> Bool {
        let triggered = longPressTriggered
        timer?.invalidate()
        timer = nil
        longPressTriggered = false
        return triggered
    }
}

// MARK: - Step Button (- / +) with long press

struct StepButton: View {
    @EnvironmentObject var themeManager: ThemeManager

    let symbol: String
    let action: () -> Void

    var disabled: Bool = false
    @State private var repeatTimer = RepeatActionTimer()
    @State private var isPressed = false

    var colors: ThemeColors { themeManager.colors }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(colors.buttonBorder, lineWidth: 1)
                .frame(width: 36, height: 36)
            Circle()
                .fill(isPressed ? colors.buttonBorder.opacity(0.15) : Color.clear)
                .frame(width: 36, height: 36)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colors.buttonLabel)
        }
        .contentShape(Circle())
        .opacity(disabled ? 0.3 : 1.0)
        .scaleEffect(isPressed ? 0.92 : 1.0)
        .animation(.easeInOut(duration: 0.1), value: isPressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed, !disabled else { return }
                    isPressed = true
                    repeatTimer.start(delay: 0.4, interval: 0.08, action: action)
                }
                .onEnded { _ in
                    isPressed = false
                    if !repeatTimer.stop(), !disabled {
                        action()
                    }
                }
        )
    }
}

// MARK: - Play / Pause Button

struct PlayPauseButton: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var themeManager: ThemeManager

    @State private var isPressed = false

    var colors: ThemeColors { themeManager.colors }

    var body: some View {
        Button {
            engine.togglePlayback()
        } label: {
            ZStack {
                Circle()
                    .fill(colors.playButton)
                    .frame(width: 80, height: 80)
                    .shadow(color: colors.playButton.opacity(0.4), radius: isPressed ? 3 : 12, y: isPressed ? 1 : 5)

                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(colors.playButtonIcon)
                    .offset(x: engine.isPlaying ? 0 : 2) // optical centering for play triangle
            }
        }
        .buttonStyle(PressedButtonStyle(isPressed: $isPressed))
        .scaleEffect(isPressed ? 0.94 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: isPressed)
        .animation(.easeInOut(duration: 0.15), value: engine.isPlaying)
    }
}

// MARK: - Pressed Button Style helper

struct PressedButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed, perform: { pressed in
                isPressed = pressed
            })
    }
}

// MARK: - Time Signature Row

struct TimeSignatureRow: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var themeManager: ThemeManager

    var colors: ThemeColors { themeManager.colors }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 28) {
                // Minus button
                StepButton(symbol: "minus", disabled: engine.beatsPerMeasure <= 1) {
                    engine.beatsPerMeasure -= 1
                }

                // Beat count display
                ZStack {
                    // Beat dot indicators
                    BeatIndicatorRow()
                        .frame(height: 6)
                        .offset(y: -36)

                    Text("\(engine.beatsPerMeasure)")
                        .font(.system(size: 52, weight: .semibold, design: .default))
                        .monospacedDigit()
                        .foregroundColor(colors.buttonLabel)
                        .frame(minWidth: 58, alignment: .center)
                }

                // Plus button
                StepButton(symbol: "plus", disabled: engine.beatsPerMeasure >= 12) {
                    engine.beatsPerMeasure += 1
                }
            }

            Text("TIME")
                .font(.system(size: 10, weight: .semibold, design: .default))
                .kerning(6)
                .foregroundColor(colors.labelText)
        }
    }
}

// MARK: - Beat Indicator Row

struct BeatIndicatorRow: View {
    @EnvironmentObject var engine: MetronomeEngine
    @EnvironmentObject var beatClock: BeatClock
    @EnvironmentObject var themeManager: ThemeManager

    var colors: ThemeColors { themeManager.colors }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<engine.beatsPerMeasure, id: \.self) { beat in
                let isActive = engine.isPlaying && beat == beatClock.currentBeat
                let isAccent = beat == 0

                Circle()
                    .fill(isActive
                          ? (isAccent ? colors.bpmNumber : colors.accent)
                          : colors.buttonBorder.opacity(0.2))
                    .frame(width: isActive ? 6 : 4, height: isActive ? 6 : 4)
                    .animation(.spring(response: 0.1, dampingFraction: 0.5), value: isActive)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView()
}

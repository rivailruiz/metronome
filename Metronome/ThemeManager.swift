import SwiftUI

// MARK: - Theme Definition

enum AppTheme: String, CaseIterable, Identifiable {
    case darkNavy = "Dark Navy"
    case beigeCream = "Beige"
    case darkTeal = "Dark Teal"

    var id: String { rawValue }

    var colors: ThemeColors {
        switch self {
        case .darkNavy:
            return ThemeColors(
                background:     Color(hex: "#3D3B6E"),
                bpmNumber:      Color(hex: "#F0556A"),
                accent:         Color(hex: "#E8835A"),
                playButton:     Color(hex: "#E8835A"),
                playButtonIcon: Color(hex: "#3D3B6E"),
                buttonBorder:   Color(hex: "#E8835A"),
                buttonLabel:    Color(hex: "#F0556A"),
                sliderTrack:    Color(hex: "#E8835A").opacity(0.35),
                sliderThumb:    Color(hex: "#E8835A"),
                labelText:      Color(hex: "#F0556A").opacity(0.75),
                divider:        Color(hex: "#F0556A").opacity(0.20)
            )
        case .beigeCream:
            return ThemeColors(
                background:     Color(hex: "#F2D18E"),
                bpmNumber:      Color(hex: "#3D3B6E"),
                accent:         Color(hex: "#E8835A"),
                playButton:     Color(hex: "#E8835A"),
                playButtonIcon: Color(hex: "#FFFFFF"),
                buttonBorder:   Color(hex: "#3D3B6E"),
                buttonLabel:    Color(hex: "#3D3B6E"),
                sliderTrack:    Color(hex: "#3D3B6E").opacity(0.25),
                sliderThumb:    Color(hex: "#3D3B6E"),
                labelText:      Color(hex: "#3D3B6E").opacity(0.65),
                divider:        Color(hex: "#3D3B6E").opacity(0.18)
            )
        case .darkTeal:
            return ThemeColors(
                background:     Color(hex: "#1E7A8C"),
                bpmNumber:      Color(hex: "#C5E8ED"),
                accent:         Color(hex: "#FFFFFF"),
                playButton:     Color(hex: "#FFFFFF"),
                playButtonIcon: Color(hex: "#1E7A8C"),
                buttonBorder:   Color(hex: "#FFFFFF"),
                buttonLabel:    Color(hex: "#FFFFFF"),
                sliderTrack:    Color(hex: "#FFFFFF").opacity(0.25),
                sliderThumb:    Color(hex: "#FFFFFF"),
                labelText:      Color(hex: "#FFFFFF").opacity(0.65),
                divider:        Color(hex: "#FFFFFF").opacity(0.18)
            )
        }
    }
}

// MARK: - Theme Colors

struct ThemeColors {
    let background:     Color
    let bpmNumber:      Color
    let accent:         Color
    let playButton:     Color
    let playButtonIcon: Color
    let buttonBorder:   Color
    let buttonLabel:    Color
    let sliderTrack:    Color
    let sliderThumb:    Color
    let labelText:      Color
    let divider:        Color
}

// MARK: - Theme Manager

final class ThemeManager: ObservableObject {
    @Published var currentTheme: AppTheme = .darkNavy

    var colors: ThemeColors { currentTheme.colors }

    func cycle() {
        let all = AppTheme.allCases
        let current = all.firstIndex(of: currentTheme) ?? 0
        currentTheme = all[(current + 1) < all.count ? current + 1 : 0]
    }
}

// MARK: - Color Hex Init

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255,
                            (int >> 8) * 17,
                            (int >> 4 & 0xF) * 17,
                            (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255,
                            int >> 16,
                            int >> 8 & 0xFF,
                            int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24,
                            int >> 16 & 0xFF,
                            int >> 8 & 0xFF,
                            int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red:     Double(r) / 255,
            green:   Double(g) / 255,
            blue:    Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

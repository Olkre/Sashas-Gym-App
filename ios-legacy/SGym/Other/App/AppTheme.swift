import SwiftUI
import UIKit

enum AppTheme {
    enum Spacing {
        static let compact: CGFloat = 4
        static let related: CGFloat = 8
        static let standard: CGFloat = 12
        static let content: CGFloat = 16
        static let screen: CGFloat = 20
        static let section: CGFloat = 24
    }

    static let screenBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1)
            : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
    })

    static let exerciseBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1)
            : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
    })

    static let dashboardBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1)
            : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
    })

    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.122, blue: 0.132, alpha: 1)
            : .white
    })

    /// Near-black fill for session exercise cards — closer to the black-tinted glass used by “This week”.
    static let blackTintedSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.072, green: 0.074, blue: 0.082, alpha: 1)
            : .white
    })

    static let secondarySurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.165, blue: 0.18, alpha: 1)
            : UIColor(red: 0.965, green: 0.965, blue: 0.955, alpha: 1)
    })

    static let controlSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.205, green: 0.21, blue: 0.228, alpha: 1)
            : UIColor(red: 0.96, green: 0.96, blue: 0.955, alpha: 1)
    })

    static let primaryText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.94, green: 0.945, blue: 0.955, alpha: 1)
            : .black
    })

    static let secondaryText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.70, green: 0.715, blue: 0.735, alpha: 1)
            : UIColor(red: 0.219, green: 0.219, blue: 0.219, alpha: 0.7)
    })

    static let skeletonFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0, alpha: 0.08)
    })

    static let skeletonFillSubtle = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.07)
            : UIColor(white: 0, alpha: 0.06)
    })

    static let primaryActionText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.89, green: 1.0, blue: 0.99, alpha: 1)
            : UIColor(red: 0.02, green: 0.24, blue: 0.36, alpha: 1)
    })

    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 1)
            : UIColor(red: 0.118, green: 0.118, blue: 1.0, alpha: 1)
    })

    static let accentBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 0.12)
            : UIColor(red: 20 / 255.0, green: 20 / 255.0, blue: 1.0, alpha: 0.06)
    })
}

enum ActivityColorSettings {
    static let higherKey = "SashasGym.activityHigherColor"
    // Retained for compatibility with previously saved preferences. The high
    // activity shade is now derived from the single user-selected color.
    static let highestKey = "SashasGym.activityHighestColor"
    static let defaultHigherHex = "30A32E"

    static func color(hex: String) -> Color {
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return .green }
        return Color(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    static func highestColor(from hex: String) -> Color {
        let base = UIColor(color(hex: hex))
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1
        guard base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            base.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return Color(
                red: Double(red + (1 - red) * 0.22),
                green: Double(green + (1 - green) * 0.22),
                blue: Double(blue + (1 - blue) * 0.22),
                opacity: Double(alpha)
            )
        }
        return Color(
            hue: Double(hue),
            saturation: Double(min(1, saturation + 0.08)),
            brightness: Double(min(1, brightness + 0.22)),
            opacity: Double(alpha)
        )
    }

    static func isDefaultColor(_ hex: String) -> Bool {
        hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .uppercased() == defaultHigherHex
    }

    static func exerciseIconColor(for title: String, from hex: String) -> Color {
        let base = UIColor(color(hex: hex))
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 1

        guard base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return color(hex: hex)
        }

        if saturation < 0.06 {
            return Color(white: min(max(Double(brightness) * 0.72, 0.48), 0.72))
        }

        let seed = title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let neighboringHue = (Double(hue) + Double(seed % 5 - 2) * 0.018 + 1)
            .truncatingRemainder(dividingBy: 1)
        return Color(
            hue: neighboringHue,
            saturation: Double(min(max(saturation, 0.5), 0.78)),
            brightness: min(max(Double(brightness) * 0.78, 0.58), 0.78),
            opacity: Double(alpha)
        )
    }

    /// The standard palette retains its yellow-to-green progression. Custom
    /// palettes tint every active level with the selected color's hue.
    static func bodyMapColor(at rawRatio: Double, from hex: String) -> Color {
        func components(_ color: Color) -> (red: Double, green: Double, blue: Double) {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
            return (Double(red), Double(green), Double(blue))
        }

        let higher = components(color(hex: hex))
        let highest = components(highestColor(from: hex))
        let palette: [(red: Double, green: Double, blue: Double)]
        if isDefaultColor(hex) {
            palette = [
                (1.00, 0.98, 0.44), // #FFFA70
                (1.00, 0.85, 0.11), // #FFDA1C
                (0.78, 0.89, 0.00), // #C7E300
                (0.49, 0.84, 0.25), // #7DD640
                higher,
                highest
            ]
        } else {
            // Pale tints lead into the selected color and darker shades, so
            // stronger activity remains distinct even for white or black.
            let darkest = (higher.red * 0.70, higher.green * 0.70, higher.blue * 0.70)
            let darker = (higher.red * 0.85, higher.green * 0.85, higher.blue * 0.85)
            palette = [0.85, 0.65, 0.40].map { white in
                (
                    higher.red + (1 - higher.red) * white,
                    higher.green + (1 - higher.green) * white,
                    higher.blue + (1 - higher.blue) * white
                )
            } + [higher, darker, darkest]
        }

        let ratio = rawRatio.isFinite ? min(max(rawRatio, 0), 1) : 0
        let scaledPosition = ratio * Double(palette.count - 1)
        let lowerIndex = min(Int(scaledPosition.rounded(.down)), palette.count - 2)
        let fraction = scaledPosition - Double(lowerIndex)
        let lower = palette[lowerIndex]
        let upper = palette[lowerIndex + 1]
        return Color(
            red: lower.red + (upper.red - lower.red) * fraction,
            green: lower.green + (upper.green - lower.green) * fraction,
            blue: lower.blue + (upper.blue - lower.blue) * fraction
        )
    }

    static func hex(color: Color) -> String {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }
}

import UIKit

enum Theme {
    /// The app's tint: orange with the default activity color, otherwise the
    /// color picked in Profile > Appearance > Activity color.
    static let accent = UIColor { traits in
        if !WeeklyProgress.usesDefaultActivityColor {
            let color = WeeklyProgress.activityUIColor
            guard traits.userInterfaceStyle == .dark else { return color }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: nil)
            return UIColor(red: r + (1 - r) * 0.2, green: g + (1 - g) * 0.2, blue: b + (1 - b) * 0.2, alpha: 1)
        }
        return traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.48, blue: 0.22, alpha: 1)
            : UIColor(red: 0.86, green: 0.32, blue: 0.08, alpha: 1)
    }

    /// Shared page background, adapting to light and dark appearance.
    static let pageBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1)
            : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
    }

    static let exerciseLogBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : pageBackground.resolvedColor(with: traits)
    }

    static let setCardBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? secondarySurface.resolvedColor(with: traits) : .white
    }

    /// SGym's `AppTheme.surface`: cards on the exercise page.
    static let surface = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.122, blue: 0.132, alpha: 1)
            : .white
    }

    /// SGym's `AppTheme.secondarySurface`.
    static let secondarySurface = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.165, blue: 0.18, alpha: 1)
            : UIColor(red: 0.965, green: 0.965, blue: 0.955, alpha: 1)
    }

    /// SGym's `AppTheme.controlSurface`: value pills on timed sets.
    static let controlSurface = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.205, green: 0.21, blue: 0.228, alpha: 1)
            : UIColor(red: 0.96, green: 0.96, blue: 0.955, alpha: 1)
    }

    /// SGym's `AppTheme.accent` (selected overview buttons, links).
    static let sgymAccent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 1)
            : UIColor(red: 0.118, green: 0.118, blue: 1.0, alpha: 1)
    }

    /// SGym's `AppTheme.accentBackground`.
    static let sgymAccentBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 0.12)
            : UIColor(red: 20 / 255.0, green: 20 / 255.0, blue: 1.0, alpha: 0.06)
    }

    /// The exercise tile and suggested values: SGym's default exercise accent.
    static let exerciseAccent = UIColor.systemBlue

    /// SGym's break timer blue.
    static let breakTint = UIColor(red: 0.157, green: 0.639, blue: 1, alpha: 1)

    static func filled(_ title: String) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.cornerStyle = .large
        configuration.baseBackgroundColor = accent
        configuration.baseForegroundColor = .white
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
            return attributes
        }
        return configuration
    }
}

enum Format {
    static func load(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = value.rounded()
        if abs(value - rounded) < 0.05, let integer = Int(exactly: rounded) {
            return String(integer)
        }
        return String(format: "%.1f", value)
    }

    static func clock(since milliseconds: Double, now: Date = Date()) -> String {
        let elapsed = max(0, now.timeIntervalSince1970 - milliseconds / 1000)
        let total = Int(elapsed)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

extension UIView {
    /// A one-pixel height that follows the display it is on.
    func hairlineHeight() -> NSLayoutConstraint {
        let height = heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale))
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: UIView, _) in
            height.constant = 1 / max(1, view.traitCollection.displayScale)
        }
        return height
    }
}

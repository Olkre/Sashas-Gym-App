import UIKit

/// The rounded row card shared by the live workout's exercises and Home's
/// previous sessions: an icon, a title, a subtitle and a Liquid Glass arrow.
/// Tapping the card or the arrow sends `.touchUpInside`.
class ExerciseRowCard: UIControl {
    static let minHeight: CGFloat = 70
    static let titleFont = UIFont.systemFont(ofSize: 17, weight: .semibold)
    static let subtitleFont = UIFont.systemFont(ofSize: 15, weight: .medium)
    static func titleFont(for traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: .headline).scaledFont(for: titleFont, compatibleWith: traits)
    }

    static func subtitleFont(for traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: subtitleFont, compatibleWith: traits)
    }

    /// Space between the title and subtitle.
    static let textSpacing: CGFloat = 2
    /// Top and bottom padding around the text when it grows past `minHeight`.
    static let textPadding: CGFloat = 12

    private static let iconLeading: CGFloat = 18
    private static let iconSize: CGFloat = 30
    private static let iconToText: CGFloat = 18
    private static let textToArrow: CGFloat = 10
    private static let arrowSize = CGSize(width: 48, height: 34)
    private static let arrowTrailing: CGFloat = 12

    /// Width left for the title and subtitle in a card this wide.
    static func textWidth(cardWidth: CGFloat, traits: UITraitCollection) -> CGFloat {
        let trailing = traits.preferredContentSizeCategory.isAccessibilityCategory
            ? iconLeading : textToArrow + arrowSize.width + arrowTrailing
        return max(1, cardWidth - iconLeading - iconSize - iconToText - trailing)
    }

    let icon = UIImageView()
    let title = UILabel()
    let subtitle = UILabel()
    /// A quieter third line under the subtitle; hidden until it has text.
    let caption = UILabel()
    let arrow = UIButton(type: .system)
    private var iconKey: String?
    private var textLeading: NSLayoutConstraint?
    private var leadingView: UIView?
    private var textToArrow: NSLayoutConstraint?
    private var textToEdge: NSLayoutConstraint?

    /// Hide the arrow for rows that don't open anything; the text takes its space.
    var showsArrow = true {
        didSet { updateTypography() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        title.textColor = .label
        title.numberOfLines = 0
        title.lineBreakMode = .byWordWrapping
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        subtitle.lineBreakMode = .byWordWrapping
        caption.textColor = .tertiaryLabel
        caption.numberOfLines = 1
        caption.isHidden = true

        if #available(iOS 26.0, *) {
            // Interactive Liquid Glass, lightly tinted blue, with a blue arrow.
            var configuration = UIButton.Configuration.prominentGlass()
            configuration.image = UIImage(systemName: "arrow.right")?
                .withConfiguration(UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
                .withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
            configuration.cornerStyle = .capsule
            arrow.configuration = configuration
            arrow.tintColor = UIColor.systemBlue.withAlphaComponent(0.16)
        } else {
            var configuration = UIButton.Configuration.tinted()
            configuration.image = UIImage(systemName: "arrow.right")
            configuration.baseForegroundColor = .systemBlue
            configuration.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.16)
            configuration.cornerStyle = .capsule
            arrow.configuration = configuration
        }
        arrow.addAction(UIAction { [weak self] _ in self?.sendActions(for: .touchUpInside) }, for: .touchUpInside)

        let text = UIStackView(arrangedSubviews: [title, subtitle, caption])
        text.axis = .vertical
        text.spacing = Self.textSpacing
        text.setCustomSpacing(4, after: subtitle)
        text.isUserInteractionEnabled = false
        icon.isUserInteractionEnabled = false
        for view in [icon, text, arrow] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        // Lets the card size itself in a stack; a table row's fixed height wins.
        let minHeight = heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minHeight)
        let textTop = text.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Self.textPadding)
        let textBottom = text.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Self.textPadding)
        for constraint in [minHeight, textTop, textBottom] { constraint.priority = .defaultHigh }
        textToArrow = text.trailingAnchor.constraint(equalTo: arrow.leadingAnchor, constant: -Self.textToArrow)
        textToEdge = text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.iconLeading)
        textLeading = text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Self.iconToText)

        NSLayoutConstraint.activate([
            minHeight, textTop, textBottom,

            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.iconLeading),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),

            textLeading!,
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            textToArrow!,

            arrow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.arrowTrailing),
            arrow.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            arrow.widthAnchor.constraint(equalToConstant: Self.arrowSize.width),
            arrow.heightAnchor.constraint(equalToConstant: Self.arrowSize.height),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        updateTypography()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: ExerciseRowCard, _) in
            card.updateTypography()
        }
    }

    private func updateTypography() {
        title.font = Self.titleFont(for: traitCollection)
        subtitle.font = Self.subtitleFont(for: traitCollection)
        caption.font = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traitCollection).withWeight(.medium)
        // The entire card opens the detail. Give the text the arrow's space at accessibility sizes.
        let show = showsArrow && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        arrow.isHidden = !show
        if show {
            textToEdge?.isActive = false
            textToArrow?.isActive = true
        } else {
            textToArrow?.isActive = false
            textToEdge?.isActive = true
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// The exercise's icon in `tint`. Remote icons load in the background and
    /// are dropped if the card was reconfigured meanwhile.
    func setIcon(_ iconName: String?, title: String, exerciseType: String?, tint: UIColor) {
        let key = "\(title)|\(iconName ?? "")"
        iconKey = key
        let source = ExerciseIcon.source(icon: iconName, title: title, exerciseType: exerciseType)
        icon.tintColor = tint
        icon.image = ExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak self] image in
                DispatchQueue.main.async {
                    guard let self, let image, self.iconKey == key else { return }
                    self.icon.image = image
                }
            }
        }
    }

    /// A larger picture (such as a plan's muscle map) in place of the icon,
    /// centered on the card's left edge; the text moves over to make room.
    /// The view brings its own width and height constraints.
    func setLeadingView(_ view: UIView) {
        leadingView?.removeFromSuperview()
        leadingView = view
        icon.isHidden = true
        view.isUserInteractionEnabled = false
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        let top = view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 10)
        let bottom = view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -10)
        textLeading?.isActive = false
        textLeading = (title.superview ?? title).leadingAnchor.constraint(equalTo: view.trailingAnchor, constant: 14)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            view.centerYAnchor.constraint(equalTo: centerYAnchor),
            top, bottom, textLeading!,
        ])
    }

    /// A plain SF Symbol in place of an exercise icon.
    func setSymbol(_ name: String, tint: UIColor) {
        iconKey = nil
        icon.tintColor = tint
        icon.image = UIImage(systemName: name)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.backgroundColor = self.isHighlighted ? .tertiarySystemGroupedBackground : .secondarySystemGroupedBackground
            }
        }
    }
}

// Reused from ios/FastGym/ExerciseCardCell.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Keep wrapped and short names on the same bottom edge, even when the
/// available label height is larger than the fitted text.
private final class FWBottomAlignedExerciseNameLabel: UILabel {
    override func drawText(in rect: CGRect) {
        let fitted = super.textRect(forBounds: rect, limitedToNumberOfLines: numberOfLines)
        super.drawText(in: CGRect(x: rect.minX, y: rect.maxY - fitted.height,
                                 width: rect.width, height: fitted.height))
    }
}

/// A table row holding one muscle group's cards in a sideways scroller that runs to the screen edges.
final class FWExerciseCardRowCell: UITableViewCell, UIScrollViewDelegate {
    struct Item {
        var exercise: FWCatalogExercise
        var lastUsed: String?
        var added: Bool
        /// Search text whose matches are tinted in the name.
        var highlight = ""
    }

    static let spacing: CGFloat = 6
    static let cardHeight: CGFloat = 90

    /// FWCard width for a row of the given width, shared with the grid so both layouts use the same cards.
    static func cardWidth(for rowWidth: CGFloat) -> CGFloat {
        let columns = CGFloat(FWExerciseCardGridCell.columns)
        return ((rowWidth - spacing * (columns - 1)) / columns).rounded(.down)
    }

    private let scroller = UIScrollView()
    private let stack = UIStackView()
    private var cards: [FWExerciseCardView] = []
    private var widthConstraints: [NSLayoutConstraint] = []
    private var cardWidth: CGFloat = 116
    var onTap: ((FWCatalogExercise) -> Void)?
    /// Reports the scroll position so the row can come back to it after a reload.
    var onScroll: ((CGFloat) -> Void)?

    /// The table rounds and clips inset-grouped rows; this row must spill to the screen edges.
    override class var layerClass: AnyClass { FWUnclippedLayer.self }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        clipsToBounds = false
        contentView.clipsToBounds = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.alwaysBounceHorizontal = true
        scroller.clipsToBounds = false
        scroller.delegate = self
        scroller.decelerationRate = .fast
        stack.axis = .horizontal
        stack.spacing = Self.spacing
        stack.alignment = .fill
        scroller.addSubview(stack)
        contentView.addSubview(scroller)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.layer.masksToBounds = false
        // Stretch the scroller past the inset cell to the table's edges, but start the first card at the cell's edge.
        let leading = frame.minX
        let width = superview?.bounds.width ?? bounds.width
        let height = Self.cardHeight
        let offset = scroller.contentOffset
        let newWidth = Self.cardWidth(for: contentView.bounds.width)
        if newWidth > 0, newWidth != cardWidth {
            cardWidth = newWidth
            widthConstraints.forEach { $0.constant = newWidth }
            stack.setNeedsLayout()
        }
        scroller.frame = CGRect(x: -leading, y: (contentView.bounds.height - height) / 2, width: width, height: height)
        let visible = cards.filter { !$0.isHidden }.count
        let contentWidth = CGFloat(visible) * cardWidth + CGFloat(max(visible - 1, 0)) * Self.spacing
        stack.frame = CGRect(x: 0, y: 0, width: contentWidth, height: height)
        scroller.contentSize = CGSize(width: contentWidth, height: height)
        let inset = UIEdgeInsets(top: 0, left: leading, bottom: 0, right: width - leading - contentView.bounds.width)
        if scroller.contentInset != inset {
            scroller.contentInset = inset
            scroller.contentOffset = CGPoint(x: -leading, y: 0)
        } else {
            scroller.contentOffset = offset
        }
    }

    func configure(items: [Item], scrollOffset: CGFloat?) {
        while cards.count < items.count {
            let card = FWExerciseCardView()
            card.addAction(UIAction { [weak self, weak card] _ in
                guard let exercise = card?.exercise else { return }
                self?.onTap?(exercise)
            }, for: .touchUpInside)
            let widthConstraint = card.widthAnchor.constraint(equalToConstant: cardWidth)
            widthConstraint.isActive = true
            widthConstraints.append(widthConstraint)
            cards.append(card)
            stack.addArrangedSubview(card)
        }
        for (index, card) in cards.enumerated() {
            if let item = items[fwSafe: index] {
                card.isHidden = false
                card.configure(item)
            } else {
                card.isHidden = true
                card.exercise = nil
            }
        }
        setNeedsLayout()
        layoutIfNeeded()
        scroller.contentOffset.x = scrollOffset ?? -scroller.contentInset.left
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?(scrollView.contentOffset.x)
    }

    /// Snap so a card's leading edge lines up with the cards' resting position.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let step = cardWidth + Self.spacing
        let leading = scrollView.contentInset.left
        let maxOffset = max(-leading, scrollView.contentSize.width + scrollView.contentInset.right - scrollView.bounds.width)
        // Past the last full stop, let the row settle at its end instead of jumping back.
        if targetContentOffset.pointee.x >= maxOffset - 1 { return }
        let projected = (targetContentOffset.pointee.x + leading) / step
        var index: CGFloat
        if velocity.x > 0.2 {
            index = ceil(projected)
        } else if velocity.x < -0.2 {
            index = floor(projected)
        } else {
            index = projected.rounded()
        }
        // Never snap backward past where a fling started.
        let current = (scrollView.contentOffset.x + leading) / step
        if velocity.x > 0.2 { index = max(index, floor(current) + 1) }
        if velocity.x < -0.2 { index = min(index, ceil(current) - 1) }
        targetContentOffset.pointee.x = min(max(index * step - leading, -leading), maxOffset)
    }
}

/// One row of a muscle group's cards laid out as a grid: up to `columns`
/// equal-width cards that don't scroll. Used while a single muscle is selected.
final class FWExerciseCardGridCell: UITableViewCell {
    static let columns = 3

    private var cards: [FWExerciseCardView] = []
    var onTap: ((FWCatalogExercise) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        for _ in 0..<Self.columns {
            let card = FWExerciseCardView()
            card.addAction(UIAction { [weak self, weak card] _ in
                guard let exercise = card?.exercise else { return }
                self?.onTap?(exercise)
            }, for: .touchUpInside)
            contentView.addSubview(card)
            cards.append(card)
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let spacing = FWExerciseCardRowCell.spacing
        let width = FWExerciseCardRowCell.cardWidth(for: contentView.bounds.width)
        let height = FWExerciseCardRowCell.cardHeight
        let top = (contentView.bounds.height - height) / 2
        for (index, card) in cards.enumerated() {
            card.frame = CGRect(x: CGFloat(index) * (width + spacing), y: top, width: width, height: height)
        }
    }

    /// Fills the row left to right; missing cards leave their slot empty.
    func configure(items: ArraySlice<FWExerciseCardRowCell.Item>) {
        let items = Array(items)
        for (index, card) in cards.enumerated() {
            if let item = items[fwSafe: index] {
                card.isHidden = false
                card.configure(item)
            } else {
                card.isHidden = true
                card.exercise = nil
            }
        }
    }
}

/// A layer that never clips, for rows that must draw past the table's rounded section.
final class FWUnclippedLayer: CALayer {
    override var masksToBounds: Bool {
        get { false }
        set {}
    }
}

final class FWExerciseCardView: UIControl {
    var exercise: FWCatalogExercise?

    private let icon = UIImageView()
    private let recency = UILabel()
    private let name = FWBottomAlignedExerciseNameLabel()
    private let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.borderColor = FWTheme.accent.cgColor

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        recency.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        recency.textColor = .secondaryLabel
        recency.textAlignment = .right
        name.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        name.textColor = .label
        name.numberOfLines = 3
        name.lineBreakMode = .byTruncatingTail
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.85
        check.tintColor = FWTheme.accent
        check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)

        for view in [icon, recency, name, check] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            recency.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            recency.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            recency.leadingAnchor.constraint(greaterThanOrEqualTo: icon.trailingAnchor, constant: 4),
            check.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            check.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            name.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            name.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 4),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(_ item: FWExerciseCardRowCell.Item) {
        exercise = item.exercise
        let source = FWExerciseIcon.source(for: item.exercise)
        icon.tintColor = FWExerciseIcon.color(for: item.exercise.name)
        icon.image = FWExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            let id = item.exercise.id
            FWExerciseIcon.load(url) { [weak self] image in
                guard let self, let image, self.exercise?.id == id else { return }
                self.icon.image = image
            }
        }
        name.attributedText = Self.highlightedName(item.exercise.name, query: item.highlight, font: name.font)
        recency.text = item.lastUsed
        recency.isHidden = item.added
        check.isHidden = !item.added
        layer.borderWidth = item.added ? 2 : 0
        accessibilityLabel = item.exercise.name
        accessibilityValue = [item.added ? "In workout" : nil, item.exercise.subtitle, item.lastUsed.map { "Last done \($0)" }]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private static func highlightedName(_ text: String, query: String, font: UIFont) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.label])
        for range in FWExerciseSearch.highlightRanges(in: text, query: query) {
            result.addAttribute(.foregroundColor, value: FWTheme.accent, range: NSRange(range, in: text))
        }
        return result
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        layer.borderColor = FWTheme.accent.resolvedColor(with: traitCollection).cgColor
    }
}

/// Mirrors the main SGym app: the icon stored in Convex wins, then a name/type guess.
@MainActor
enum FWExerciseIcon {
    enum Source {
        case asset(String)
        case symbol(String)
        case remote(URL)
    }

    private static let cache = NSCache<NSURL, UIImage>()

    static func source(for exercise: FWCatalogExercise) -> Source {
        source(icon: exercise.icon, title: exercise.name, exerciseType: exercise.exerciseType)
    }

    static func source(icon: String?, title: String, exerciseType: String?) -> Source {
        let name = icon ?? defaultIcon(title: title, exerciseType: exerciseType) ?? "dumbbell.fill"
        if name.hasPrefix("generated:"), let url = generatedURL(String(name.dropFirst("generated:".count))) {
            return .remote(url)
        }
        if name == "ExerciseIcons/cardio" { return .symbol("figure.run") }
        if name.hasPrefix("ExerciseIcons/") { return .asset(name) }
        return .symbol(name)
    }

    /// The image to show right away; remote icons show a cached copy or a dumbbell until they load.
    static func placeholder(for source: Source) -> UIImage? {
        switch source {
        case .asset(let name):
            return UIImage(named: name)?.withRenderingMode(.alwaysTemplate) ?? UIImage(systemName: "dumbbell.fill")
        case .symbol(let name):
            return UIImage(systemName: name) ?? UIImage(systemName: "dumbbell.fill")
        case .remote(let url):
            return cache.object(forKey: url as NSURL) ?? UIImage(systemName: "dumbbell.fill")
        }
    }

    static func load(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let cached = cache.object(forKey: url as NSURL) {
            completion(cached)
            return
        }
        Task {
            let image: UIImage?
            if let (data, response) = try? await URLSession.shared.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let decoded = UIImage(data: data) {
                // Generated icons are PNGs; tint their shape like the bundled template icons.
                image = decoded.withRenderingMode(.alwaysTemplate)
                cache.setObject(image!, forKey: url as NSURL)
            } else {
                image = nil
            }
            completion(image)
        }
    }

    /// Generated icons are served by the deployment's HTTP site at /exercise-icon.
    private static func generatedURL(_ id: String) -> URL? {
        guard var parts = URLComponents(url: ConvexConfiguration.deploymentURL, resolvingAgainstBaseURL: false) else { return nil }
        let host = parts.host?.replacingOccurrences(of: ".convex.cloud", with: ".convex.site")
        parts.host = host
        parts.path = "/exercise-icon"
        parts.queryItems = [URLQueryItem(name: "id", value: id)]
        return parts.url
    }

    /// Same per-name palette as the main app's add-exercise tiles.
    static func color(for title: String) -> UIColor {
        let light: [UIColor] = [
            UIColor(red: 0.039, green: 0.588, blue: 0.039, alpha: 1),
            UIColor(red: 0.07, green: 0.55, blue: 0.59, alpha: 1),
            UIColor(red: 0.47, green: 0.32, blue: 0.77, alpha: 1),
            UIColor(red: 0.85, green: 0.44, blue: 0.16, alpha: 1),
            UIColor(red: 0.20, green: 0.46, blue: 0.85, alpha: 1),
            UIColor(red: 0.80, green: 0.26, blue: 0.46, alpha: 1),
        ]
        let dark: [UIColor] = [
            UIColor(red: 0.46, green: 0.84, blue: 0.46, alpha: 1),
            UIColor(red: 0.35, green: 0.80, blue: 0.85, alpha: 1),
            UIColor(red: 0.70, green: 0.55, blue: 0.95, alpha: 1),
            UIColor(red: 0.95, green: 0.65, blue: 0.40, alpha: 1),
            UIColor(red: 0.50, green: 0.70, blue: 0.98, alpha: 1),
            UIColor(red: 0.95, green: 0.55, blue: 0.70, alpha: 1),
        ]
        let index = title.unicodeScalars.reduce(0) { $0 + Int($1.value) } % light.count
        return UIColor { $0.userInterfaceStyle == .dark ? dark[index] : light[index] }
    }

    static func defaultIcon(title: String, exerciseType: String?) -> String? {
        let t = title.lowercased()
        if t.contains("bench") { return "ExerciseIcons/benchpress" }
        if t.contains("overhead extension") || t.contains("overhead") { return "ExerciseIcons/tricepoverheadextension" }
        if t.contains("tricep") || t.contains("pushdown") { return "ExerciseIcons/tricepoverheadextension" }
        if t.contains("lat pull") || t.contains("pulldown") { return "ExerciseIcons/latpulldown" }
        if t.contains("barbell row") { return "ExerciseIcons/barbellrow" }
        if t.contains("cable row") || t.contains("seated row") { return "ExerciseIcons/cablerow" }
        if t.contains("cable lateral") || t.contains("lateral raise") { return "ExerciseIcons/cablelateralraise" }
        if t.contains("cable") { return "ExerciseIcons/cable" }
        if t.contains("face pull") { return "ExerciseIcons/facepull" }
        if t.contains("pec deck") || t.contains("fly") { return "ExerciseIcons/pecdeck" }
        if t.contains("dip") { return "ExerciseIcons/dipstation" }
        if t.contains("curl") { return "ExerciseIcons/hammercurl" }
        if t.contains("squat") { return "ExerciseIcons/squat" }
        if t.contains("leg press") { return "ExerciseIcons/legpress" }
        if t.contains("leg extension") { return "ExerciseIcons/legextension" }
        if t.contains("leg curl") || t.contains("hamstring") { return "ExerciseIcons/legcurl" }
        if t.contains("smith") { return "ExerciseIcons/smithmachine" }
        if t.contains("barbell") || t.contains("deadlift") { return "ExerciseIcons/barbell" }
        if t.contains("pull-up") || t.contains("chin-up") { return "ExerciseIcons/pullupbar" }
        if t.contains("push-up") || t.contains("bodyweight") { return "ExerciseIcons/bodyweight" }
        if t.contains("abs") || t.contains("crunch") { return "ExerciseIcons/absmachine" }
        if t.contains("run") || t.contains("treadmill") { return "figure.run" }
        if t.contains("walk") { return "figure.walk" }
        if t.contains("cycle") || t.contains("bike") { return "figure.outdoor.cycle" }
        if t.contains("machine") { return "ExerciseIcons/machine" }
        switch exerciseType?.lowercased() {
        case "barbell": return "ExerciseIcons/barbell"
        case "cable": return "ExerciseIcons/cable"
        case "machine": return "ExerciseIcons/machine"
        case "smith": return "ExerciseIcons/smithmachine"
        case "calisthenics": return "ExerciseIcons/bodyweight"
        case "cardio": return "figure.run"
        default: return nil
        }
    }
}

enum FWRecency {
    /// Short label like "today", "3d", "2wk" or "4mo" for a timestamp in milliseconds.
    static func label(sinceMilliseconds value: Double, now: Date = Date()) -> String {
        let days = Int(max(0, now.timeIntervalSince1970 - value / 1000) / 86_400)
        switch days {
        case 0: return "today"
        case 1..<7: return "\(days)d"
        case 7..<60: return "\(days / 7)wk"
        case 60..<365: return "\(days / 30)mo"
        default: return "\(days / 365)y"
        }
    }
}

private extension Array {
    subscript(fwSafe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

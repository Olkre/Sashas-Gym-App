import UIKit

/// Controls whether opening search displays previously searched queries.
enum SearchHistorySettings {
    static let preferenceKey = "FastGym.recentSearches"
    static let didChange = Notification.Name("FastGym.recentSearchesDidChange")

    /// Default off so opening search keeps its existing layout until opted in.
    static var enabled: Bool {
        get { isEnabled() }
        set { setEnabled(newValue) }
    }

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: preferenceKey)
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        let previous = defaults.bool(forKey: preferenceKey)
        defaults.set(enabled, forKey: preferenceKey)
        if previous != enabled {
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
}

/// Device-local, account-scoped recent search query history per search surface.
enum SearchQueryHistory {
    enum Scope: String, CaseIterable {
        case exercises
        case settings
    }

    static let maxCount = 10

    private static func storageKey(for scope: Scope, account: String?) -> String {
        let normalizedAccount = account?.trimmingCharacters(in: .whitespacesAndNewlines)
        let scopeAccount = (normalizedAccount?.isEmpty == false ? normalizedAccount! : "local")
        return "FastGym.searchHistory.\(scope.rawValue).\(scopeAccount)"
    }

    static func normalize(_ rawQuery: String) -> String {
        rawQuery
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
            .joined(separator: " ")
    }

    static func queries(for scope: Scope, account: String?, defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: storageKey(for: scope, account: account)) ?? []
    }

    static func record(
        _ rawQuery: String,
        for scope: Scope,
        account: String?,
        limit: Int = maxCount,
        defaults: UserDefaults = .standard
    ) {
        let normalized = normalize(rawQuery)
        guard !normalized.isEmpty, limit > 0 else { return }
        var list = queries(for: scope, account: account, defaults: defaults)
        list.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
        list.insert(normalized, at: 0)
        if list.count > limit {
            list = Array(list.prefix(limit))
        }
        defaults.set(list, forKey: storageKey(for: scope, account: account))
    }

    static func remove(_ rawQuery: String, for scope: Scope, account: String?, defaults: UserDefaults = .standard) {
        let normalized = normalize(rawQuery)
        guard !normalized.isEmpty else { return }
        var list = queries(for: scope, account: account, defaults: defaults)
        list.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
        if list.isEmpty {
            defaults.removeObject(forKey: storageKey(for: scope, account: account))
        } else {
            defaults.set(list, forKey: storageKey(for: scope, account: account))
        }
    }

    static func clear(for scope: Scope, account: String?, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey(for: scope, account: account))
    }

    static func removeAll(account: String?, defaults: UserDefaults = .standard) {
        for scope in Scope.allCases {
            clear(for: scope, account: account, defaults: defaults)
        }
    }
}

/// Compact horizontal strip of recent search query chips shown above the catalog when search opens empty.
@MainActor
final class RecentSearchQueriesView: UIView {
    var onSelect: ((String) -> Void)?
    var onClear: (() -> Void)?

    private let headerRow = UIStackView()
    private let titleLabel = UILabel()
    private let clearButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let chipStack = UIStackView()
    private let rootStack = UIStackView()
    private var displayedQueries: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        titleLabel.text = AppLanguage.text("Recent searches")
        titleLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .secondaryLabel
        titleLabel.numberOfLines = 1
        titleLabel.accessibilityTraits = .header

        var clearConfig = UIButton.Configuration.plain()
        clearConfig.title = AppLanguage.text("Clear")
        clearConfig.baseForegroundColor = .secondaryLabel
        clearConfig.contentInsets = .init(top: 6, leading: 10, bottom: 6, trailing: 0)
        clearConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .preferredFont(forTextStyle: .subheadline)
            return out
        }
        clearButton.configuration = clearConfig
        clearButton.accessibilityLabel = AppLanguage.text("Clear recent searches")
        clearButton.accessibilityIdentifier = "recentSearch.clear"
        clearButton.setContentHuggingPriority(.required, for: .horizontal)
        clearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        clearButton.addAction(UIAction { [weak self] _ in self?.onClear?() }, for: .touchUpInside)

        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8
        headerRow.isLayoutMarginsRelativeArrangement = true
        headerRow.directionalLayoutMargins = .init(top: 0, leading: 20, bottom: 0, trailing: 20)
        headerRow.addArrangedSubview(titleLabel)
        headerRow.addArrangedSubview(clearButton)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.clipsToBounds = false
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)

        chipStack.axis = .horizontal
        chipStack.alignment = .center
        chipStack.spacing = 8
        chipStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(chipStack)

        NSLayoutConstraint.activate([
            chipStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            chipStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            chipStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            chipStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            scrollView.heightAnchor.constraint(equalTo: chipStack.heightAnchor),
        ])

        rootStack.axis = .vertical
        rootStack.spacing = 6
        rootStack.isLayoutMarginsRelativeArrangement = true
        rootStack.directionalLayoutMargins = .init(top: 4, leading: 0, bottom: 6, trailing: 0)
        rootStack.addArrangedSubview(headerRow)
        rootStack.addArrangedSubview(scrollView)
        pin(rootStack)
    }

    required init?(coder: NSCoder) { nil }

    func configure(queries: [String]) {
        titleLabel.text = AppLanguage.text("Recent searches")
        clearButton.configuration?.title = AppLanguage.text("Clear")
        clearButton.accessibilityLabel = AppLanguage.text("Clear recent searches")
        guard queries != displayedQueries else { return }
        displayedQueries = queries
        chipStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, query) in queries.enumerated() {
            chipStack.addArrangedSubview(makeChip(for: query, index: index))
        }
        scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: 0)
    }

    func height(for width: CGFloat) -> CGFloat {
        guard !displayedQueries.isEmpty else { return 0 }
        let measured = rootStack.systemLayoutSizeFitting(
            CGSize(width: max(1, width), height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return ceil(measured)
    }

    private func makeChip(for query: String, index: Int) -> UIButton {
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = .glass()
        } else {
            config = .gray()
            config.cornerStyle = .capsule
        }
        config.title = query
        config.titleLineBreakMode = .byTruncatingTail
        config.image = UIImage(
            systemName: "clock.arrow.circlepath",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        )
        config.imagePadding = 6
        config.baseForegroundColor = .label
        config.contentInsets = .init(top: 8, leading: 12, bottom: 8, trailing: 14)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .preferredFont(forTextStyle: .subheadline)
            return out
        }

        let button = UIButton(configuration: config)
        button.accessibilityLabel = query
        button.accessibilityHint = AppLanguage.text("Search again")
        button.accessibilityIdentifier = "recentSearch.chip.\(index)"
        button.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        button.addAction(UIAction { [weak self] _ in
            self?.onSelect?(query)
        }, for: .primaryActionTriggered)
        return button
    }
}

import UIKit

/// A Home heading with its section actions on a separate line at accessibility sizes.
final class HomeSectionHeader: UIView {
    private let stack: UIStackView
    private let spacer = UIView()
    private let title: UILabel
    private let actions: UIView

    init(title: UILabel, actions: UIView) {
        self.title = title
        self.actions = actions
        stack = UIStackView()
        super.init(frame: .zero)
        title.adjustsFontForContentSizeCategory = true
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        [title, spacer, actions].forEach(stack.addArrangedSubview)
        stack.spacing = HomeSpacing.itemGap
        pin(stack)
        updateLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (header: HomeSectionHeader, _) in
            header.updateLayout()
        }
    }

    required init?(coder: NSCoder) { nil }

    private func updateLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        stack.axis = stacked ? .vertical : .horizontal
        stack.alignment = stacked ? .leading : .center
        spacer.isHidden = stacked
        // One line beside the buttons: a wrapped title would keep a narrow layout's line breaks when the width changes.
        title.numberOfLines = stacked ? 0 : 1
        let buttons = (actions as? UIStackView)?.arrangedSubviews.compactMap { $0 as? UIButton } ?? [actions as? UIButton].compactMap { $0 }
        for button in buttons {
            // The title gives way before a button's label does.
            button.setContentCompressionResistancePriority(stacked ? .defaultHigh : UILayoutPriority(999), for: .horizontal)
            button.configuration?.titleLineBreakMode = stacked ? .byWordWrapping : .byTruncatingTail
            button.setNeedsUpdateConfiguration()
        }
    }
}

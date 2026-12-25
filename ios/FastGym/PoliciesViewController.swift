import UIKit

/// Mirrors SGym's Data & Privacy Policy view (`expo/app/policies.tsx`).
public final class PoliciesViewController: UIViewController {
    private struct PolicySection {
        let title: String
        let body: String
    }

    private static let sections: [PolicySection] = [
        PolicySection(
            title: "1. Data We Collect",
            body: "We collect account and app usage data needed to run the app, including email, display name, profile image, and your workout records."
        ),
        PolicySection(
            title: "2. Analytics",
            body: "We use PostHog to understand how the app is used and to monitor AI feature performance. Analytics may include your app account identifier, sign-in and feature-use events, and limited event details such as exercise or workout counts, model names, token counts, response timing, and service logs. We do not send workout contents, AI prompts, or AI responses to PostHog. We do not send your email address or display name to PostHog."
        ),
        PolicySection(
            title: "3. Cloud Storage",
            body: "Signed-in account details and synced workouts are stored in cloud infrastructure so they can sync across devices. Workouts in the local workout log stay on the device. They are excluded from device backups and are removed when you delete the app."
        ),
        PolicySection(
            title: "4. Potential Visibility",
            body: "Some of your data, such as profile details and workout-related information, may potentially be visible to other users where app features allow it."
        ),
        PolicySection(
            title: "5. Your Deletion Rights",
            body: "You can delete your account and related training data at any time from profile settings. Deletion is permanent."
        ),
        PolicySection(
            title: "6. Consent",
            body: "By creating an account, you confirm that you understand and agree to this data collection, storage, and visibility policy."
        ),
    ]

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "Data & Privacy"
        view.backgroundColor = Theme.pageBackground

        if navigationController?.viewControllers.first === self || presentingViewController != nil {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .done,
                target: self,
                action: #selector(donePressed)
            )
        }

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
        ])

        buildContent()
    }

    private func buildContent() {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        let cardStack = UIStackView()
        cardStack.axis = .vertical
        cardStack.spacing = 16
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)

        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
        ])

        let titleLabel = UILabel()
        titleLabel.text = "Data & Privacy Policy"
        titleLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: .systemFont(ofSize: 26, weight: .bold))
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0
        cardStack.addArrangedSubview(titleLabel)

        let subtitleLabel = UILabel()
        subtitleLabel.text = "Please review this before creating an account."
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0
        cardStack.addArrangedSubview(subtitleLabel)
        cardStack.setCustomSpacing(20, after: subtitleLabel)

        for section in Self.sections {
            let sectionStack = UIStackView()
            sectionStack.axis = .vertical
            sectionStack.spacing = 6

            let header = UILabel()
            header.text = section.title
            header.font = .preferredFont(forTextStyle: .headline)
            header.adjustsFontForContentSizeCategory = true
            header.textColor = .label
            header.numberOfLines = 0

            let body = UILabel()
            body.text = section.body
            body.font = .preferredFont(forTextStyle: .body)
            body.adjustsFontForContentSizeCategory = true
            body.textColor = .secondaryLabel
            body.numberOfLines = 0

            sectionStack.addArrangedSubview(header)
            sectionStack.addArrangedSubview(body)
            cardStack.addArrangedSubview(sectionStack)
        }

        contentStack.addArrangedSubview(card)
    }

    @objc private func donePressed() {
        dismiss(animated: true)
    }
}

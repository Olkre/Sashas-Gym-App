import UIKit

/// Every saved Form check, grouped by exercise with the most recent first.
/// Tapping one reopens its report from the stored poses. Swipe to delete,
/// with a few seconds to undo.
final class LiftFormHistoryViewController: UIViewController, UICollectionViewDelegate {
    private struct Section: Hashable {
        let key: String
        let title: String
    }

    private let store: GymStore?
    private var history: LiftFormHistory { LiftFormHistory.current(store) }
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, UUID>!
    private let toast = LiftFormToast()
    /// Swiped away and waiting out the undo toast; removed from disk when it goes.
    private var pendingDeletion: [UUID] = []
    private var observer: NSObjectProtocol?
    /// Limits the list, e.g. to one exercise's recordings; nil lists every check.
    private let filter: ((LiftFormHistory) -> [FormCheckRecord])?

    init(store: GymStore?, title: String? = nil, filter: ((LiftFormHistory) -> [FormCheckRecord])? = nil) {
        self.store = store
        self.filter = filter
        super.init(nibName: nil, bundle: nil)
        self.title = title ?? AppLanguage.text("Form check history")
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .never

        var list = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        list.backgroundColor = .clear
        list.headerMode = .supplementary
        list.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, let id = self.dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: AppLanguage.text("Delete")) { [weak self] _, _, done in
                self?.delete(id)
                done(true)
            }
            delete.image = UIImage(systemName: "trash")
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: list))
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, UUID> { [weak self] cell, _, id in
            guard let self, let record = self.history.record(id) else { return }
            FormCheckRowStyle.configure(cell, record: record, history: self.history)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] header, _, indexPath in
            guard let self else { return }
            var content = UIListContentConfiguration.prominentInsetGroupedHeader()
            content.text = self.dataSource.sectionIdentifier(for: indexPath.section)?.title
            header.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }

        toast.install(in: view)
        observer = NotificationCenter.default.addObserver(forName: LiftFormHistory.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload(animated: true) }
        }
        reload(animated: false)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        commitDeletions()
    }

    private func reload(animated: Bool) {
        let records = (filter?(history) ?? history.records).filter { !pendingDeletion.contains($0.id) }
        var order: [Section] = []
        var items: [Section: [UUID]] = [:]
        for record in records {
            let section = Section(key: record.exerciseId ?? "lift:\(record.lift)", title: record.exerciseName)
            if items[section] == nil { order.append(section) }
            items[section, default: []].append(record.id)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Section, UUID>()
        snapshot.appendSections(order)
        for section in order { snapshot.appendItems(items[section] ?? [], toSection: section) }
        // A finished clip or a changed exercise changes a row without changing its id.
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
        setNeedsUpdateContentUnavailableConfiguration()
    }

    override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
        guard dataSource.snapshot().numberOfItems == 0 else {
            contentUnavailableConfiguration = nil
            return
        }
        var empty = UIContentUnavailableConfiguration.empty()
        empty.image = UIImage(systemName: "figure.strengthtraining.traditional")
        empty.text = AppLanguage.text("No saved checks")
        empty.secondaryText = AppLanguage.text("Checks you film or upload are saved here, so you can reopen them without waiting.")
        contentUnavailableConfiguration = empty
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath), let record = history.record(id) else { return }
        openFormCheck(record, store: store)
    }

    // MARK: - Deleting

    private func delete(_ id: UUID) {
        pendingDeletion.append(id)
        reload(animated: true)
        UISelectionFeedbackGenerator().selectionChanged()
        toast.show(
            AppLanguage.text("Check deleted"),
            symbol: "trash.fill",
            action: AppLanguage.text("Undo"),
            actionSymbol: "arrow.uturn.backward",
            actionLabel: AppLanguage.text("Undo deleting this check"),
            onTimeout: { [weak self] in self?.commitDeletions() }
        ) { [weak self] in
            guard let self else { return }
            self.pendingDeletion.removeAll()
            self.reload(animated: true)
        }
    }

    private func commitDeletions() {
        let ids = pendingDeletion
        pendingDeletion.removeAll()
        ids.forEach(history.delete)
    }
}

// MARK: - Rows

/// The look of a saved check in lists: a thumbnail, when it was, reps and the main finding.
@MainActor
enum FormCheckRowStyle {
    static let thumbnailSize = CGSize(width: 48, height: 64)

    static func content(_ record: FormCheckRecord, history: LiftFormHistory, title: String? = nil) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title ?? record.dateTitle
        content.textProperties.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        content.textProperties.adjustsFontForContentSizeCategory = true
        let saving = history.savingClips.contains(record.id)
        content.secondaryText = saving ? AppLanguage.text("Saving clip…") : record.resultLine
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.adjustsFontForContentSizeCategory = true
        content.textToSecondaryTextVerticalPadding = 3
        if let image = history.thumbnail(record) {
            content.image = image
        } else {
            content.image = UIImage(systemName: "figure.strengthtraining.traditional")
            content.imageProperties.tintColor = .tertiaryLabel
        }
        content.imageProperties.maximumSize = thumbnailSize
        content.imageProperties.reservedLayoutSize = thumbnailSize
        content.imageProperties.cornerRadius = 10
        content.imageToTextPadding = 14
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0)
        return content
    }

    static func levelIcon(_ record: FormCheckRecord) -> UIImageView {
        let icon = UIImageView()
        if let level = record.worstLevel {
            icon.image = UIImage(systemName: level.symbol)
            icon.tintColor = level.color
        }
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        icon.isAccessibilityElement = false
        return icon
    }

    static func configure(_ cell: UICollectionViewListCell, record: FormCheckRecord, history: LiftFormHistory) {
        cell.contentConfiguration = content(record, history: history)
        cell.accessories = [
            .customView(configuration: .init(customView: levelIcon(record), placement: .trailing(), reservedLayoutWidth: .custom(24))),
            .disclosureIndicator(),
        ]
        cell.accessibilityLabel = [record.dateTitle, record.resultLine].joined(separator: ", ")
        cell.accessibilityHint = AppLanguage.text("Opens this check.")
    }
}

/// A tappable saved-check row for card stacks, styled like the history list.
final class FormCheckRowButton: UIControl {
    let recordID: UUID
    private let content: UIListContentView

    init(record: FormCheckRecord, history: LiftFormHistory) {
        recordID = record.id
        content = UIListContentView(configuration: FormCheckRowStyle.content(record, history: history))
        super.init(frame: .zero)
        let icon = FormCheckRowStyle.levelIcon(record)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.forward"))
        chevron.tintColor = .tertiaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium).applying(UIImage.SymbolConfiguration(weight: .semibold))
        let row = UIStackView(arrangedSubviews: [content, icon, chevron])
        row.alignment = .center
        row.spacing = 10
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        content.setContentHuggingPriority(.defaultLow, for: .horizontal)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [record.dateTitle, record.resultLine].joined(separator: ", ")
        accessibilityHint = AppLanguage.text("Opens this check.")
    }

    required init?(coder: NSCoder) { nil }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.backgroundColor = self.isHighlighted ? UIColor.label.withAlphaComponent(0.06) : .clear
            }
        }
    }
}

// MARK: - Opening

extension UIViewController {
    /// Loads a saved check's poses and pushes its report. Nothing is tracked again.
    func openFormCheck(_ record: FormCheckRecord, store: GymStore?, configure: ((LiftFormReportViewController) -> Void)? = nil) {
        guard !FormCheckOpening.isOpening else { return }
        FormCheckOpening.isOpening = true
        let history = LiftFormHistory.current(store)
        Task { [weak self] in
            defer { FormCheckOpening.isOpening = false }
            do {
                let current = history.record(record.id) ?? record
                let frames: [PoseFrame]
                if current.originalVideoExtension != nil, history.video(for: current) != nil {
                    frames = (try? await history.loadFrames(current)) ?? []
                } else {
                    frames = try await history.loadFrames(current)
                    guard !frames.isEmpty else { throw LiftFormVideoError.unreadable }
                }
                guard let self else { return }
                let report = LiftFormReportViewController(record: current, frames: frames, store: store)
                self.navigationController?.pushViewController(report, animated: true)
                configure?(report)
            } catch {
                guard let self else { return }
                let alert = UIAlertController(
                    title: AppLanguage.text("Couldn't open this check"),
                    message: AppLanguage.text("Its saved data couldn't be read. You can delete it and check the video again."),
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
                alert.addAction(UIAlertAction(title: AppLanguage.text("Delete check"), style: .destructive) { _ in history.delete(record.id) })
                self.present(alert, animated: true)
            }
        }
    }
}

@MainActor
private enum FormCheckOpening {
    /// One at a time, so a double tap doesn't push two reports.
    static var isOpening = false
}

// MARK: - Toast

/// A glass toast with one action that hides itself after a few seconds (longer with VoiceOver).
@MainActor
final class LiftFormToast {
    private let toast = UndoToast()
    private var hideWork: DispatchWorkItem?
    private var onTimeout: (() -> Void)?

    func install(in view: UIView) {
        toast.translatesAutoresizingMaskIntoConstraints = false
        toast.alpha = 0
        toast.isHidden = true
        toast.onDismiss = { [weak self] in self?.timedOut() }
        view.addSubview(toast)
        NSLayoutConstraint.activate([
            toast.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            toast.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            toast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
        ])
    }

    /// `perform` runs on the action button; `onTimeout` when the toast goes without it.
    func show(_ message: String, symbol: String, action: String, actionSymbol: String, actionLabel: String,
              onTimeout: (() -> Void)? = nil, perform: @escaping () -> Void) {
        // A toast replaced before it timed out still lets its change go ahead.
        let previous = self.onTimeout
        self.onTimeout = onTimeout
        previous?()
        toast.configure(symbol: symbol, action: action, actionSymbol: actionSymbol)
        toast.show(message: message, undoLabel: actionLabel)
        toast.onUndo = { [weak self] in
            self?.onTimeout = nil
            self?.hide()
            perform()
        }
        let reduce = UIAccessibility.isReduceMotionEnabled
        if toast.isHidden {
            toast.isHidden = false
            toast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        }
        toast.superview?.bringSubviewToFront(toast)
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.toast.alpha = 1
            self.toast.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: message)
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.timedOut()
            self?.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (UIAccessibility.isVoiceOverRunning ? 8 : 4), execute: work)
    }

    func hide() {
        hideWork?.cancel()
        guard !toast.isHidden else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.28, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.toast.alpha = 0
            self.toast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.95, y: 0.95)
        } completion: { _ in
            if self.toast.alpha == 0 { self.toast.isHidden = true }
        }
    }

    private func timedOut() {
        hideWork?.cancel()
        let action = onTimeout
        onTimeout = nil
        action?()
    }
}

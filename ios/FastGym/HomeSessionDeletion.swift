import UIKit

extension Notification.Name {
    /// Posted after a past workout's own Delete button removed it on the
    /// server; `object` is the session id. Lists showing it reload.
    static let workoutDeleted = Notification.Name("FastGym.workoutDeleted")
}

/// SGym's `SessionDeletionUndo`: a swiped-away workout stays on the server
/// until its 5 second Undo window ends. Undo brings back the latest one.
@MainActor
final class SessionDeletionUndo {
    private(set) var hiddenIDs: Set<String> = []
    private(set) var pendingIDs: [String] = []
    /// Runs whenever the hidden or pending sessions change.
    var onChange: (() -> Void)?
    /// Runs after a deletion reaches the server, or fails (the row comes back).
    var onFinish: ((Error?) -> Void)?

    private let delay: TimeInterval
    private let delete: (String) async throws -> Void
    private var tasks: [String: Task<Void, Never>] = [:]

    init(delay: TimeInterval = 5, delete: @escaping (String) async throws -> Void) {
        self.delay = delay
        self.delete = delete
    }

    func schedule(_ id: String) {
        guard !hiddenIDs.contains(id) else { return }
        hiddenIDs.insert(id)
        pendingIDs.append(id)
        onChange?()
        tasks[id] = Task { [weak self, delay] in
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            await self?.commit(id)
        }
    }

    func undo() {
        guard let id = pendingIDs.popLast() else { return }
        tasks.removeValue(forKey: id)?.cancel()
        hiddenIDs.remove(id)
        onChange?()
    }

    private func commit(_ id: String) async {
        // Undo is gone once the permanent deletion starts.
        pendingIDs.removeAll { $0 == id }
        onChange?()
        do {
            try await delete(id)
            tasks[id] = nil
            onFinish?(nil)
        } catch {
            tasks[id] = nil
            hiddenIDs.remove(id)
            onChange?()
            onFinish?(error)
        }
    }
}

/// Holds a row that slides left to uncover a red trash pill, like the live
/// workout's exercise cards. Dragging far enough and letting go deletes.
final class SwipeToDeleteRow: UIView, UIGestureRecognizerDelegate {
    var onDelete: (() -> Void)?
    /// So the list can close the other rows when this one opens.
    var onReveal: (() -> Void)?
    var isRevealed: Bool { offset < 0 }

    let content: UIControl
    /// Slides instead of `content`, so a row that scales itself when pressed keeps its own transform.
    private let slider = UIView()
    private let trash = UIButton(type: .system)
    private var trashWidth: NSLayoutConstraint?
    private var offset: CGFloat = 0
    private var panStart: CGFloat = 0
    private var isArmed = false
    private let armFeedback = UIImpactFeedbackGenerator(style: .medium)

    private static let pillWidth: CGFloat = 76
    private static let pillHeight: CGFloat = 52
    private static let revealWidth: CGFloat = pillWidth + 10

    init(content: UIControl, accessibilityName: String) {
        self.content = content
        super.init(frame: .zero)

        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "trash.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        configuration.baseBackgroundColor = .systemRed
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        trash.configuration = configuration
        trash.accessibilityLabel = AppLanguage.text("Delete")
        trash.alpha = 0
        trash.translatesAutoresizingMaskIntoConstraints = false
        trash.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        addSubview(trash)

        slider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(slider)
        slider.pin(content)
        let width = trash.widthAnchor.constraint(equalToConstant: Self.pillWidth)
        trashWidth = width
        NSLayoutConstraint.activate([
            slider.topAnchor.constraint(equalTo: topAnchor),
            slider.bottomAnchor.constraint(equalTo: bottomAnchor),
            slider.leadingAnchor.constraint(equalTo: leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: trailingAnchor),
            width,
            trash.trailingAnchor.constraint(equalTo: trailingAnchor),
            trash.centerYAnchor.constraint(equalTo: centerYAnchor),
            trash.heightAnchor.constraint(equalToConstant: Self.pillHeight),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        content.addGestureRecognizer(pan)

        // VoiceOver and Voice Control get Delete as a custom action.
        content.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: AppLanguage.text("Delete")) { [weak self] _ in
                self?.onDelete?()
                return true
            },
        ]
        trash.accessibilityLabel = "Delete \(accessibilityName)"
    }

    required init?(coder: NSCoder) {
        nil
    }

    func close(animated: Bool = true) {
        isArmed = false
        setOffset(0, animated: animated)
    }

    private func setOffset(_ value: CGFloat, animated: Bool) {
        offset = value
        let apply = {
            self.slider.transform = CGAffineTransform(translationX: value, y: 0)
            self.updateTrashWidth()
            self.layoutIfNeeded()
            let progress = min(1, -value / Self.revealWidth)
            self.trash.alpha = progress
            self.trash.transform = CGAffineTransform(scaleX: 0.6 + 0.4 * progress, y: 0.6 + 0.4 * progress)
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: apply)
        } else {
            apply()
        }
    }

    private var deleteThreshold: CGFloat {
        max(Self.revealWidth + 60, bounds.width * 0.55)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            panStart = offset
            armFeedback.prepare()
        case .changed:
            let raw = panStart + pan.translation(in: self).x
            // Follow the finger left; resist dragging right of rest.
            let value = raw > 0 ? raw * 0.2 : raw
            setOffset(value, animated: false)
            setArmed(-value >= deleteThreshold)
        case .ended, .cancelled:
            let velocity = pan.velocity(in: self).x
            if isArmed, pan.state == .ended, velocity < 300 {
                isArmed = false
                onDelete?()
                return
            }
            setArmed(false)
            let reveal = velocity < -300 || (velocity < 300 && offset < -Self.revealWidth / 2)
            setOffset(reveal ? -Self.revealWidth : 0, animated: true)
            if reveal { onReveal?() }
        default:
            break
        }
    }

    /// Armed: the pill stretches across the whole gap, with a haptic tap.
    private func setArmed(_ armed: Bool) {
        guard armed != isArmed else { return }
        isArmed = armed
        armFeedback.impactOccurred()
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.updateTrashWidth()
            self.layoutIfNeeded()
        }
    }

    private func updateTrashWidth() {
        trashWidth?.constant = isArmed ? max(Self.pillWidth, -offset - 10) : Self.pillWidth
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        // Horizontal drags only, so Home still scrolls.
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }
}

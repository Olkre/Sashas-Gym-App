// Reused from ios/FastGym/SetNoteView.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// A set's note under its row, like SGym's "Set note" field. Collapses to
/// nothing while the set has no note; tap it to edit.
final class FWSetNoteView: UIControl {
    var onTap: (() -> Void)?

    private let background = UIView()
    private let icon = UIImageView(image: UIImage(systemName: "text.bubble"))
    private let label = UILabel()
    private var emptyHeight: NSLayoutConstraint!
    private(set) var note: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        background.backgroundColor = .fwFitnessRulerBackground
        background.layer.cornerRadius = 14
        background.layer.cornerCurve = .continuous
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)

        icon.tintColor = .secondaryLabel
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.numberOfLines = 0
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)

        emptyHeight = heightAnchor.constraint(equalToConstant: 0)
        // Gives way to the empty height while there's no note.
        let bottom = background.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor, constant: FWSetRowView.rulerGap),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottom,
            row.topAnchor.constraint(equalTo: background.topAnchor, constant: 11),
            row.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -11),
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Edit the note"
        addAction(UIAction { [weak self] _ in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.onTap?()
        }, for: .touchUpInside)
        setNote(nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func setNote(_ note: String?) {
        let text = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.note = text.isEmpty ? nil : text
        label.text = text
        emptyHeight.isActive = text.isEmpty
        background.isHidden = text.isEmpty
        isUserInteractionEnabled = !text.isEmpty
        isAccessibilityElement = !text.isEmpty
        accessibilityLabel = "Note, \(text)"
    }

    override var isHighlighted: Bool {
        didSet { background.alpha = isHighlighted ? 0.7 : 1 }
    }

    /// SGym's note editor, as a text alert. `onSave` gets the trimmed text;
    /// an empty note removes it.
    static func editor(note: String?, onSave: @escaping (String) -> Void) -> UIAlertController {
        let hasNote = !(note ?? "").isEmpty
        let alert = UIAlertController(title: hasNote ? "Edit Note" : "Add Note", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = note
            field.placeholder = "Set note"
            field.autocapitalizationType = .sentences
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if hasNote {
            alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in onSave("") })
        }
        let save = UIAlertAction(title: "Save", style: .default) { [weak alert] _ in
            onSave(alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        }
        alert.addAction(save)
        alert.preferredAction = save
        return alert
    }
}

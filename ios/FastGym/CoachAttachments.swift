import UIKit
import Vision
import PhotosUI
import UniformTypeIdentifiers

/// A screenshot or file added to the Coach composer. Coach models get text,
/// so screenshots are read on the device and only their text is sent.
struct CoachAttachment: Identifiable {
    enum Kind { case image, file }
    let id = UUID()
    var kind: Kind
    var name: String
    var thumbnail: UIImage?
    /// nil while the text is still being read.
    var text: String?
    var failed = false

    var isReady: Bool { text != nil || failed }
}

enum CoachAttachmentReader {
    /// Coach accepts messages up to 16,000 characters, typed text included.
    static let messageLimit = 15_800

    /// Reads a screenshot's text top to bottom, keeping words on the same row
    /// together so table-style screenshots (sets × reps × weight) stay readable.
    static func recognizeText(in image: UIImage) async -> String? {
        guard let cgImage = image.cgImage else { return nil }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                do {
                    try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
                    let text = rows(from: request.results ?? [])
                    continuation.resume(returning: text.isEmpty ? nil : text)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    static func rows(from observations: [VNRecognizedTextObservation]) -> String {
        let items = observations.compactMap { observation -> (box: CGRect, text: String)? in
            guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            return (observation.boundingBox, text)
        }
        // Vision's origin is bottom-left; read from the top.
        var rows: [[(box: CGRect, text: String)]] = []
        for item in items.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = rows.last?.first, abs(last.box.midY - item.box.midY) < max(last.box.height, item.box.height) * 0.5 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }.joined(separator: "\n")
    }

    static func readFile(_ url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// The text sent with a message, labelled per attachment and capped in size.
    static func combinedText(_ attachments: [CoachAttachment], typed: String = "") -> (text: String, truncated: Bool) {
        var parts: [String] = []
        var remaining = max(0, messageLimit - typed.count - 2)
        var truncated = false
        for attachment in attachments {
            guard let text = attachment.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            let label = attachment.kind == .image ? "\(attachment.name) (text read from the screenshot)" : attachment.name
            let header = "--- \(label) ---\n"
            guard remaining > header.count + 20 else { truncated = true; break }
            var body = text
            if header.count + body.count > remaining {
                body = String(body.prefix(remaining - header.count))
                truncated = true
            }
            parts.append(header + body)
            remaining -= header.count + body.count
        }
        return (parts.joined(separator: "\n\n"), truncated)
    }

    static func thumbnail(_ image: UIImage, side: CGFloat = 96) -> UIImage {
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// Chips above the composer's text: a thumbnail or file icon, a spinner while
/// reading, and a remove button.
final class CoachAttachmentStrip: UIView {
    var onRemove: ((UUID) -> Void)?
    private let scroll = UIScrollView()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        stack.axis = .horizontal
        stack.spacing = 8
        pin(scroll)
        scroll.pin(stack)
        stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor).isActive = true
        heightAnchor.constraint(equalToConstant: 52).isActive = true
    }
    required init?(coder: NSCoder) { nil }

    func configure(_ attachments: [CoachAttachment]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for attachment in attachments { stack.addArrangedSubview(chip(attachment)) }
    }

    private func chip(_ attachment: CoachAttachment) -> UIView {
        let chip = UIView()
        chip.backgroundColor = UIColor.label.withAlphaComponent(0.06)
        chip.layer.cornerRadius = 12
        chip.layer.cornerCurve = .continuous

        let icon = UIImageView()
        icon.layer.cornerRadius = 8
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        if let thumbnail = attachment.thumbnail {
            icon.image = thumbnail
            icon.contentMode = .scaleAspectFill
        } else {
            icon.image = UIImage(systemName: attachment.kind == .file ? "doc.text" : "photo")
            icon.contentMode = .center
            icon.tintColor = .secondaryLabel
        }
        icon.widthAnchor.constraint(equalToConstant: 36).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 36).isActive = true

        let title = CoachStyle.label(attachment.name, font: .preferredFont(forTextStyle: .caption1).withWeight(.medium))
        let status = CoachStyle.label(attachment.failed ? "No text found" : attachment.text == nil ? "Reading…" : "\(attachment.text!.count) characters",
                                      font: .preferredFont(forTextStyle: .caption2), color: attachment.failed ? .systemRed : .secondaryLabel)
        let labels = CoachStyle.stack([title, status], spacing: 1)

        var removeConfig = UIButton.Configuration.plain()
        removeConfig.image = UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15))
        removeConfig.baseForegroundColor = .tertiaryLabel
        removeConfig.contentInsets = .init(top: 4, leading: 2, bottom: 4, trailing: 4)
        let remove = UIButton(configuration: removeConfig)
        remove.accessibilityLabel = "Remove \(attachment.name)"
        remove.addAction(UIAction { [weak self] _ in self?.onRemove?(attachment.id) }, for: .touchUpInside)

        var views: [UIView] = [icon, labels]
        if !attachment.isReady {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            views.append(spinner)
        }
        views.append(remove)
        let row = CoachStyle.stack(views, axis: .horizontal, spacing: 8, alignment: .center)
        chip.pin(row, insets: .init(top: 6, leading: 6, bottom: 6, trailing: 4))
        chip.accessibilityElements = [labels, remove]
        return chip
    }
}

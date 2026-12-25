import UIKit

/// Profile photos for people shown in the app, downloaded once and cached.
@MainActor
enum ProfileAvatar {
    private static let cache = NSCache<NSURL, UIImage>()

    static func initials(_ name: String) -> String {
        let text = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return text.isEmpty ? "M" : text
    }

    static func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    static func load(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let cached = cached(url) {
            completion(cached)
            return
        }
        Task {
            // Decoding happens in the detached download task, off the main thread.
            let image = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                return UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 120, height: 120))
            }.value
            if let image { cache.setObject(image, forKey: url as NSURL) }
            completion(image)
        }
    }
}

/// Small overlapping profile photos, like SGym's "Others are doing" tiles.
/// Shows up to three faces; with more people, two faces and a "+N" count.
final class AvatarStackView: UIView {
    static let size: CGFloat = 24
    private static let overlap: CGFloat = 8
    private static let ring: CGFloat = 2
    private static let maxShown = 3

    private var bubbles: [UIImageView] = []
    private var initials: [UILabel] = []
    private var urls: [URL?] = []
    private var shown = 0

    /// The ring around each face; match it to whatever the stack sits on.
    var ringColor: UIColor = .secondarySystemGroupedBackground {
        didSet { updateRings() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for _ in 0..<Self.maxShown {
            let bubble = UIImageView()
            bubble.contentMode = .scaleAspectFill
            bubble.clipsToBounds = true
            bubble.layer.cornerRadius = Self.size / 2
            bubble.layer.borderWidth = Self.ring
            bubble.backgroundColor = Theme.secondarySurface
            let label = UILabel()
            label.font = .systemFont(ofSize: 10, weight: .bold)
            label.textColor = .secondaryLabel
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            bubble.addSubview(label)
            bubbles.append(bubble)
            initials.append(label)
            urls.append(nil)
        }
        // The first face sits on top, like SGym's stack.
        for bubble in bubbles.reversed() { addSubview(bubble) }
        updateRings()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: CGSize {
        guard shown > 0 else { return .zero }
        return CGSize(width: Self.size + CGFloat(shown - 1) * (Self.size - Self.overlap), height: Self.size)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, bubble) in bubbles.enumerated() {
            bubble.frame = CGRect(x: CGFloat(index) * (Self.size - Self.overlap), y: (bounds.height - Self.size) / 2,
                                  width: Self.size, height: Self.size)
            initials[index].frame = bubble.bounds.insetBy(dx: 2, dy: 2)
        }
    }

    func configure(people: [OthersExercise.Person], totalCount: Int) {
        let total = max(totalCount, people.count)
        let faces = total > Self.maxShown ? Array(people.prefix(Self.maxShown - 1)) : Array(people.prefix(Self.maxShown))
        let extra = total - faces.count
        shown = faces.count + (extra > 0 && !faces.isEmpty ? 1 : 0)
        for index in bubbles.indices {
            let bubble = bubbles[index]
            let label = initials[index]
            if let person = faces[safe: index] {
                bubble.isHidden = false
                label.font = .systemFont(ofSize: 10, weight: .bold)
                label.text = ProfileAvatar.initials(person.name)
                let url = person.imageUrl.flatMap(URL.init(string:))
                urls[index] = url
                let image = url.flatMap(ProfileAvatar.cached)
                bubble.image = image
                label.isHidden = image != nil
                if let url, image == nil {
                    ProfileAvatar.load(url) { [weak self] loaded in
                        guard let self, let loaded, self.urls[index] == url else { return }
                        self.bubbles[index].image = loaded
                        self.initials[index].isHidden = true
                    }
                }
            } else if index == faces.count, extra > 0, !faces.isEmpty {
                bubble.isHidden = false
                urls[index] = nil
                bubble.image = nil
                label.isHidden = false
                label.font = .roundedDigits(10, .bold)
                label.text = "+\(extra)"
            } else {
                bubble.isHidden = true
                urls[index] = nil
                bubble.image = nil
            }
        }
        isHidden = shown == 0
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateRings()
    }

    private func updateRings() {
        let color = ringColor.resolvedColor(with: traitCollection).cgColor
        bubbles.forEach { $0.layer.borderColor = color }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

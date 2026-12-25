import PhotosUI
import UIKit

/// SGym's `SessionImageCompressor`: longest side 1280 px, JPEG at 0.72.
enum SessionPhotoCompressor {
    static let maxPixelSide: CGFloat = 1_280
    static let jpegQuality: CGFloat = 0.72

    static func jpegData(from image: UIImage) -> Data? {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longest = max(pixelWidth, pixelHeight)
        guard longest > 0 else { return nil }
        guard longest > maxPixelSide else { return image.jpegData(compressionQuality: jpegQuality) }
        let scale = maxPixelSide / longest
        let size = CGSize(width: max(1, (pixelWidth * scale).rounded(.down)),
                          height: max(1, (pixelHeight * scale).rounded(.down)))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: jpegQuality)
    }
}

/// Loads and caches workout photos by URL.
@MainActor
enum SessionPhotoLoader {
    private static let cache = NSCache<NSString, UIImage>()

    static func cached(_ url: String) -> UIImage? {
        cache.object(forKey: url as NSString)
    }

    static func store(_ image: UIImage, for url: String) {
        cache.setObject(image, forKey: url as NSString)
    }

    static func load(_ url: String) async -> UIImage? {
        if let image = cached(url) { return image }
        guard let address = URL(string: url),
              let (data, _) = try? await URLSession.shared.data(from: address),
              let image = UIImage(data: data) else { return nil }
        store(image, for: url)
        return image
    }
}

/// The workout photo, full screen. Tap Done or swipe down to close.
final class SessionPhotoViewController: UIViewController {
    private let url: String
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)

    init(url: String) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    static func sheet(url: String) -> UIViewController {
        let navigation = UINavigationController(rootViewController: SessionPhotoViewController(url: url))
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Workout Photo"
        view.backgroundColor = Theme.pageBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Workout photo"
        imageView.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            imageView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        if let image = SessionPhotoLoader.cached(url) {
            imageView.image = image
        } else {
            spinner.startAnimating()
            Task {
                imageView.image = await SessionPhotoLoader.load(url)
                spinner.stopAnimating()
            }
        }
    }
}

/// Picks a photo from the library (no permission needed) and hands back its image.
final class SessionPhotoPicker: NSObject, PHPickerViewControllerDelegate {
    private var onPick: ((UIImage) -> Void)?
    private static var active: SessionPhotoPicker?

    static func present(from presenter: UIViewController, onPick: @escaping (UIImage) -> Void) {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        let delegate = SessionPhotoPicker()
        delegate.onPick = onPick
        active = delegate
        picker.delegate = delegate
        presenter.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        let onPick = self.onPick
        Self.active = nil
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { object, _ in
            guard let image = object as? UIImage else { return }
            DispatchQueue.main.async { onPick?(image) }
        }
    }
}

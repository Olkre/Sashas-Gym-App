import UIKit

enum ProfilePhotoCropMath {
    static let maxOutputSide: CGFloat = 1024
    static let maxZoomMultiplier: CGFloat = 4

    static func minimumZoomScale(imageSize: CGSize, cropSide: CGFloat) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0, cropSide > 0 else { return 1 }
        return max(cropSide / imageSize.width, cropSide / imageSize.height)
    }

    static func centeredContentOffset(contentSize: CGSize, cropSide: CGFloat) -> CGPoint {
        CGPoint(
            x: max(0, (contentSize.width - cropSide) / 2),
            y: max(0, (contentSize.height - cropSide) / 2)
        )
    }

    static func cropRect(
        imageSize: CGSize,
        cropSide: CGFloat,
        contentOffset: CGPoint,
        zoomScale: CGFloat
    ) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, cropSide > 0, zoomScale > 0 else {
            return CGRect(origin: .zero, size: imageSize)
        }
        let side = min(imageSize.width, imageSize.height, cropSide / zoomScale)
        let x = min(max(0, contentOffset.x / zoomScale), max(0, imageSize.width - side))
        let y = min(max(0, contentOffset.y / zoomScale), max(0, imageSize.height - side))
        return CGRect(x: x, y: y, width: side, height: side)
    }

    static func renderCroppedImage(
        _ image: UIImage,
        cropRect: CGRect,
        maxOutputSide: CGFloat = Self.maxOutputSide
    ) -> UIImage? {
        guard image.size.width > 0, image.size.height > 0, cropRect.width > 0, cropRect.height > 0 else {
            return nil
        }
        let pixelSide = cropRect.width * image.scale
        let outSide = min(maxOutputSide, max(1, pixelSide.rounded()))
        let outScale = outSide / cropRect.width

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: outSide, height: outSide), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: outSide, height: outSide)))
            image.draw(
                in: CGRect(
                    x: -cropRect.minX * outScale,
                    y: -cropRect.minY * outScale,
                    width: image.size.width * outScale,
                    height: image.size.height * outScale
                )
            )
        }
    }
}

/// Interactive square/circle cropper for profile photos using native pan and pinch-to-zoom.
final class ProfilePhotoCropViewController: UIViewController, UIScrollViewDelegate {
    private let sourceImage: UIImage
    private let onCrop: (UIImage) -> Void
    private let onCancel: () -> Void

    private let stageView = CropStageView()
    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let overlayView = CropMaskOverlayView()
    private let titleLabel = UILabel()
    private let hintLabel = UILabel()
    private let cancelButton = UIButton(type: .system)
    private let resetButton = UIButton(type: .system)
    private let chooseButton = UIButton(type: .system)

    private var lastCropSide: CGFloat = 0

    init(image: UIImage, onCrop: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
        self.sourceImage = image
        self.onCrop = onCrop
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        titleLabel.text = AppLanguage.text("Move and Scale")
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.text = AppLanguage.text("Pinch and drag to frame your photo")
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        hintLabel.textAlignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        stageView.backgroundColor = .black
        stageView.clipsToBounds = true
        stageView.scrollTarget = scrollView
        stageView.translatesAutoresizingMaskIntoConstraints = false

        scrollView.delegate = self
        scrollView.clipsToBounds = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceVertical = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast

        imageView.image = sourceImage
        imageView.contentMode = .scaleAspectFit
        imageView.frame = CGRect(origin: .zero, size: sourceImage.size)
        scrollView.addSubview(imageView)
        scrollView.contentSize = sourceImage.size

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        overlayView.isUserInteractionEnabled = false
        overlayView.translatesAutoresizingMaskIntoConstraints = false

        stageView.addSubview(scrollView)
        stageView.addSubview(overlayView)

        var cancelConfig = UIButton.Configuration.plain()
        cancelConfig.title = AppLanguage.text("Cancel")
        cancelConfig.baseForegroundColor = UIColor.white.withAlphaComponent(0.9)
        cancelConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        cancelButton.configuration = cancelConfig
        cancelButton.addAction(UIAction { [weak self] _ in self?.onCancel() }, for: .touchUpInside)

        var resetConfig = UIButton.Configuration.plain()
        resetConfig.title = AppLanguage.text("Reset")
        resetConfig.baseForegroundColor = UIColor.white.withAlphaComponent(0.85)
        resetConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        resetButton.configuration = resetConfig
        resetButton.isEnabled = false
        resetButton.alpha = 0.35
        resetButton.addAction(UIAction { [weak self] _ in self?.resetCrop(animated: true) }, for: .touchUpInside)

        var chooseConfig = UIButton.Configuration.filled()
        chooseConfig.title = AppLanguage.text("Choose")
        chooseConfig.cornerStyle = .capsule
        chooseConfig.baseBackgroundColor = Theme.accent
        chooseConfig.baseForegroundColor = .white
        chooseConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)
        chooseConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        chooseButton.configuration = chooseConfig
        chooseButton.addAction(UIAction { [weak self] _ in self?.confirmCrop() }, for: .touchUpInside)

        let controlsRow = UIStackView(arrangedSubviews: [cancelButton, UIView(), resetButton, chooseButton])
        controlsRow.alignment = .center
        controlsRow.spacing = 8
        controlsRow.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stageView)
        view.addSubview(titleLabel)
        view.addSubview(hintLabel)
        view.addSubview(controlsRow)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            stageView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            stageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stageView.bottomAnchor.constraint(equalTo: hintLabel.topAnchor, constant: -12),

            overlayView.topAnchor.constraint(equalTo: stageView.topAnchor),
            overlayView.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
            overlayView.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            overlayView.trailingAnchor.constraint(equalTo: stageView.trailingAnchor),

            hintLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            hintLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            hintLabel.bottomAnchor.constraint(equalTo: controlsRow.topAnchor, constant: -14),

            controlsRow.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            controlsRow.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            controlsRow.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            controlsRow.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let stageBounds = stageView.bounds
        let side = max(120, min(stageBounds.width, stageBounds.height) - 40)
        guard abs(side - lastCropSide) > 0.5 else { return }

        let oldSide = lastCropSide
        let oldMinScale = scrollView.minimumZoomScale
        let zoomRatio = oldSide > 0 && oldMinScale > 0 ? scrollView.zoomScale / oldMinScale : 1
        let centerFracX = oldSide > 0 && scrollView.contentSize.width > 0
            ? (scrollView.contentOffset.x + oldSide / 2) / scrollView.contentSize.width
            : 0.5
        let centerFracY = oldSide > 0 && scrollView.contentSize.height > 0
            ? (scrollView.contentOffset.y + oldSide / 2) / scrollView.contentSize.height
            : 0.5

        lastCropSide = side
        let cropFrame = CGRect(
            x: ((stageBounds.width - side) / 2).rounded(),
            y: ((stageBounds.height - side) / 2).rounded(),
            width: side,
            height: side
        )
        scrollView.frame = cropFrame
        overlayView.updateMask(cropFrame: cropFrame)

        let minScale = ProfilePhotoCropMath.minimumZoomScale(imageSize: sourceImage.size, cropSide: side)
        scrollView.minimumZoomScale = minScale
        scrollView.maximumZoomScale = minScale * ProfilePhotoCropMath.maxZoomMultiplier

        if oldSide == 0 {
            scrollView.zoomScale = minScale
            scrollView.contentOffset = ProfilePhotoCropMath.centeredContentOffset(
                contentSize: scrollView.contentSize,
                cropSide: side
            )
        } else {
            let nextScale = min(scrollView.maximumZoomScale, max(minScale, minScale * zoomRatio))
            scrollView.zoomScale = nextScale
            let targetX = centerFracX * scrollView.contentSize.width - side / 2
            let targetY = centerFracY * scrollView.contentSize.height - side / 2
            let maxX = max(0, scrollView.contentSize.width - side)
            let maxY = max(0, scrollView.contentSize.height - side)
            scrollView.contentOffset = CGPoint(
                x: min(maxX, max(0, targetX)),
                y: min(maxY, max(0, targetY))
            )
        }
        updateResetState()
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateResetState()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateResetState()
    }

    // MARK: - Actions

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > scrollView.minimumZoomScale * 1.15 {
            resetCrop(animated: true)
            return
        }
        let targetScale = min(scrollView.maximumZoomScale, scrollView.minimumZoomScale * 2.2)
        let point = gesture.location(in: imageView)
        let width = scrollView.bounds.width / targetScale
        let height = scrollView.bounds.height / targetScale
        let zoomRect = CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
        scrollView.zoom(to: zoomRect, animated: true)
    }

    private func resetCrop(animated: Bool) {
        guard lastCropSide > 0 else { return }
        let apply = {
            self.scrollView.zoomScale = self.scrollView.minimumZoomScale
            self.scrollView.contentOffset = ProfilePhotoCropMath.centeredContentOffset(
                contentSize: self.scrollView.contentSize,
                cropSide: self.lastCropSide
            )
            self.updateResetState()
        }
        if animated {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut], animations: apply)
        } else {
            apply()
        }
    }

    private func updateResetState() {
        guard lastCropSide > 0 else { return }
        let centered = ProfilePhotoCropMath.centeredContentOffset(
            contentSize: scrollView.contentSize,
            cropSide: lastCropSide
        )
        let isZoomed = scrollView.zoomScale > scrollView.minimumZoomScale * 1.01
        let isPanned = hypot(scrollView.contentOffset.x - centered.x, scrollView.contentOffset.y - centered.y) > 2
        let active = isZoomed || isPanned
        resetButton.isEnabled = active
        resetButton.alpha = active ? 1 : 0.35
    }

    private func confirmCrop() {
        guard lastCropSide > 0 else { return }
        let rect = ProfilePhotoCropMath.cropRect(
            imageSize: sourceImage.size,
            cropSide: lastCropSide,
            contentOffset: scrollView.contentOffset,
            zoomScale: scrollView.zoomScale
        )
        let cropped = ProfilePhotoCropMath.renderCroppedImage(sourceImage, cropRect: rect) ?? sourceImage
        onCrop(cropped)
    }
}

private final class CropStageView: UIView {
    weak var scrollTarget: UIScrollView?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }
        return scrollTarget ?? super.hitTest(point, with: event)
    }
}

private final class CropMaskOverlayView: UIView {
    private let scrimLayer = CAShapeLayer()
    private let ringLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrimLayer.fillRule = .evenOdd
        scrimLayer.fillColor = UIColor.black.withAlphaComponent(0.62).cgColor
        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.strokeColor = UIColor.white.withAlphaComponent(0.85).cgColor
        ringLayer.lineWidth = 1.5
        layer.addSublayer(scrimLayer)
        layer.addSublayer(ringLayer)
    }

    required init?(coder: NSCoder) { nil }

    func updateMask(cropFrame: CGRect) {
        scrimLayer.frame = bounds
        ringLayer.frame = bounds
        let outer = UIBezierPath(rect: bounds)
        let circle = UIBezierPath(ovalIn: cropFrame)
        outer.append(circle)
        scrimLayer.path = outer.cgPath
        ringLayer.path = circle.cgPath
    }
}

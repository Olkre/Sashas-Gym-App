import UIKit

/// Lets a body map be pinched, panned and double-tapped to zoom.
/// Panning only turns on once zoomed, so a flat map never steals the page scroll.
final class ZoomableBodyMapView: UIView, UIScrollViewDelegate {
    let canvas: BodyMapCanvasView
    private let scrollView = UIScrollView()
    var onRegionTap: ((Int) -> Void)?
    private static let maximumZoom: CGFloat = 4
    private static let doubleTapZoom: CGFloat = 2.5

    init(canvas: BodyMapCanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = Self.maximumZoom
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.layer.cornerRadius = 14
        scrollView.layer.cornerCurve = .continuous
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.addSubview(canvas)
        addSubview(scrollView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard scrollView.frame != bounds else { return }
        // A new size starts the map over from its resting size.
        scrollView.zoomScale = 1
        scrollView.frame = bounds
        canvas.frame = bounds
        scrollView.contentSize = bounds.size
        updateSharpness()
    }

    /// Returns the map to its resting size.
    func resetZoom(animated: Bool) {
        guard scrollView.zoomScale != 1 else { return }
        scrollView.setZoomScale(1, animated: animated)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let id = canvas.regionID(near: recognizer.location(in: canvas), slop: 12 / max(1, scrollView.zoomScale)) else { return }
        onRegionTap?(id)
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.01 {
            resetZoom(animated: true)
            return
        }
        let point = recognizer.location(in: canvas)
        let size = CGSize(width: bounds.width / Self.doubleTapZoom, height: bounds.height / Self.doubleTapZoom)
        scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                   width: size.width, height: size.height), animated: true)
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        canvas
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1.01
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        updateSharpness()
    }

    /// The map draws itself as vectors, so redraw at the zoomed size instead of stretching pixels.
    private func updateSharpness() {
        let displayScale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        let target = displayScale * max(1, scrollView.zoomScale)
        guard abs(canvas.contentScaleFactor - target) > 0.01 else { return }
        canvas.contentScaleFactor = target
        canvas.setNeedsDisplay()
    }
}

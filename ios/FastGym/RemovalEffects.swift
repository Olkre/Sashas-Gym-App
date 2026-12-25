import UIKit
import MetalKit

/// One snapshot, one texture and one instanced draw per frame. Particle motion
/// runs in the vertex shader; there are no particle views or per-frame arrays.
@MainActor
enum ParticleDissolve {
    static let duration: CFTimeInterval = 0.48
    private static let resources = DissolveResources()
    private static var activeCount = 0

    static func prepare() { _ = resources }

    static func cancel(in window: UIWindow?) {
        window?.subviews.compactMap { $0 as? DissolveView }.forEach { $0.finish() }
    }

    /// Returns false when the normal row fade should be used instead.
    @discardableResult
    static func run(view: UIView) -> Bool {
        guard !UIAccessibility.isReduceMotionEnabled, activeCount < 2,
              ProcessInfo.processInfo.thermalState != .critical,
              UIApplication.shared.applicationState == .active,
              let resources, let window = view.window else { return false }
        var visible = view.convert(view.bounds, to: window).intersection(window.bounds)
        var ancestor = view.superview
        while let parent = ancestor {
            if parent.clipsToBounds { visible = visible.intersection(parent.convert(parent.bounds, to: window)) }
            ancestor = parent.superview
        }
        guard !visible.isNull, visible.width > 1, visible.height > 1 else { return false }
        let crop = view.convert(visible, from: window)
        let format = UIGraphicsImageRendererFormat()
        // Keep snapshot and texture allocation bounded, even on large displays.
        format.scale = min(2, sqrt(750_000 / (crop.width * crop.height)))
        format.opaque = false
        format.preferredRange = .standard
        var captured = false
        let image = UIGraphicsImageRenderer(size: crop.size, format: format).image { _ in
            captured = view.drawHierarchy(in: CGRect(x: -crop.minX, y: -crop.minY,
                                                    width: view.bounds.width, height: view.bounds.height),
                                          afterScreenUpdates: true)
        }
        guard captured, let cgImage = image.cgImage,
              let texture = try? MTKTextureLoader(device: resources.device).newTexture(cgImage: cgImage,
                  options: [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft.rawValue]) else { return false }
        let overlay = DissolveView(frame: visible.insetBy(dx: -32, dy: -40),
                                   imageSize: visible.size, texture: texture, resources: resources)
        activeCount += 1
        overlay.onFinish = { activeCount -= 1 }
        window.addSubview(overlay)
        overlay.draw()
        // Also release the drawable/texture if the app backgrounds mid-effect.
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { overlay.finish() }
        return true
    }
}

@MainActor
fileprivate final class DissolveResources {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "dissolveVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "dissolveFragment")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.device = device; self.queue = queue; self.pipeline = pipeline
    }
}

@MainActor
final class DissolveView: MTKView, MTKViewDelegate {
    private struct Uniforms {
        var dimensions: SIMD4<Float>
        var grid: SIMD4<Float>
        var timing: SIMD4<Float>
    }
    private let resources: DissolveResources
    private let snapshot: MTLTexture
    private let imageSize: CGSize
    private let tile: Float
    private let columns: Int
    private let rows: Int
    private var started: CFTimeInterval?
    private(set) var renderedFrames = 0
    var onFinish: (() -> Void)?

    fileprivate init(frame: CGRect, imageSize: CGSize, texture: MTLTexture, resources: DissolveResources) {
        self.resources = resources; snapshot = texture; self.imageSize = imageSize
        var size = max(3, sqrt(imageSize.width * imageSize.height / 6000))
        // Rounding the grid can exceed the area estimate; cap the actual count.
        while Int(ceil(imageSize.width / size)) * Int(ceil(imageSize.height / size)) > 8192 { size += 0.5 }
        tile = Float(size)
        columns = Int(ceil(imageSize.width / size)); rows = Int(ceil(imageSize.height / size))
        super.init(frame: frame, device: resources.device)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        isOpaque = false; backgroundColor = .clear
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        // Render at 2x at most; the particles are already only a few points wide.
        contentScaleFactor = min(2, traitCollection.displayScale)
        delegate = self
        enableSetNeedsDisplay = false
        isPaused = false
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard window != nil, UIApplication.shared.applicationState == .active else { finish(); return }
        let now = CACurrentMediaTime()
        if started == nil { started = now }
        let time = now - (started ?? now)
        guard time < ParticleDissolve.duration else { finish(); return }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let command = resources.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { finish(); return }
        var uniforms = Uniforms(
            dimensions: SIMD4<Float>(Float(bounds.width), Float(bounds.height), Float(imageSize.width), Float(imageSize.height)),
            grid: SIMD4<Float>(32, 40, tile, Float(columns)),
            timing: SIMD4<Float>(Float(time), Float(ParticleDissolve.duration), 0, 0))
        encoder.setRenderPipelineState(resources.pipeline)
        withUnsafeBytes(of: &uniforms) { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
        encoder.setFragmentTexture(snapshot, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: columns * rows)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
        renderedFrames += 1
    }

    func finish() {
        isPaused = true
        delegate = nil
        removeFromSuperview()
        let completion = onFinish
        onFinish = nil
        completion?()
    }
}

/// "Removed <exercise>" with an Undo button, in an interactive glass capsule.
/// Swipe it sideways or down to dismiss; that only hides it, and whatever it
/// offered to undo goes ahead as if it had timed out.
final class UndoToast: UIView {
    var onUndo: (() -> Void)?
    /// Called after a swipe has taken the toast off screen.
    var onDismiss: (() -> Void)?

    private let glass: UIVisualEffectView
    private let label = UILabel()
    private let undo = UIButton(type: .system)
    private let icon = UIImageView(image: UIImage(systemName: "trash.fill"))

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.isInteractive = true
            glass = UIVisualEffectView(effect: effect)
            glass.cornerConfiguration = .capsule()
        } else {
            glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            glass.clipsToBounds = true
        }
        super.init(frame: frame)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)

        label.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .label
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var configuration = UIButton.Configuration.plain()
        configuration.title = "Undo"
        configuration.image = UIImage(systemName: "arrow.uturn.backward")
        configuration.imagePadding = 5
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        configuration.baseForegroundColor = Theme.accent
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.systemFont(ofSize: 15, weight: .bold)
            return attributes
        }
        undo.configuration = configuration
        undo.setContentHuggingPriority(.required, for: .horizontal)
        undo.setContentCompressionResistancePriority(.required, for: .horizontal)
        undo.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .touchUpInside)

        icon.tintColor = .secondaryLabel
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [icon, label, undo])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: 52),
            stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor),
        ])
        accessibilityElements = [label, undo]
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned(_:))))
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let translation = pan.translation(in: superview)
        switch pan.state {
        case .began:
            // Take over from any show or hide animation still running.
            layer.removeAllAnimations()
            alpha = 1
            transform = .identity
        case .changed:
            // Sideways and down follow the finger; up resists.
            let y = translation.y > 0 ? translation.y : -sqrt(-translation.y) * 2
            transform = CGAffineTransform(translationX: translation.x, y: y)
            alpha = 1 - min(0.5, max(abs(translation.x) / bounds.width, translation.y / 120) * 0.5)
        case .ended, .cancelled, .failed:
            let velocity = pan.velocity(in: superview)
            let sideways = pan.state == .ended
                && (abs(translation.x) > bounds.width * 0.35 || (abs(velocity.x) > 600 && abs(velocity.x) > abs(velocity.y)))
            let down = pan.state == .ended && !sideways && (translation.y > 36 || velocity.y > 500)
            if sideways || down {
                dismissBySwipe(translation: translation, velocity: velocity, sideways: sideways)
            } else {
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.transform = .identity
                    self.alpha = 1
                }
            }
        default:
            break
        }
    }

    /// VoiceOver's escape gesture stands in for the swipe.
    override func accessibilityPerformEscape() -> Bool {
        guard !isHidden else { return false }
        dismissBySwipe(translation: .zero, velocity: .zero, sideways: false)
        return true
    }

    private func dismissBySwipe(translation: CGPoint, velocity: CGPoint, sideways: Bool) {
        UISelectionFeedbackGenerator().selectionChanged()
        let width = superview?.bounds.width ?? bounds.width
        let end: CGAffineTransform
        if sideways {
            let direction: CGFloat = (velocity.x == 0 ? translation.x : velocity.x) < 0 ? -1 : 1
            end = CGAffineTransform(translationX: direction * width, y: max(0, translation.y))
        } else {
            end = CGAffineTransform(translationX: translation.x, y: bounds.height + 80)
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.transform = end
            self.alpha = 0
        } completion: { _ in
            self.isHidden = true
            self.transform = .identity
            self.onDismiss?()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26.0) {
            glass.layer.cornerRadius = bounds.height / 2
        }
    }

    /// Repurposes the toast for another one-tap action, such as Reload.
    func configure(symbol: String, action: String, actionSymbol: String) {
        icon.image = UIImage(systemName: symbol)
        undo.configuration?.title = action
        undo.configuration?.image = UIImage(systemName: actionSymbol)
    }

    func show(name: String) {
        show(message: "Removed \(name)", undoLabel: "Undo removing \(name)")
    }

    func show(message: String, undoLabel: String) {
        label.text = message
        undo.accessibilityLabel = undoLabel
    }
}

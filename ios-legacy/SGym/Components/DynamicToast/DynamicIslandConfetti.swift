import SwiftUI
import UIKit

/// One render-server particle system, rather than a stateful SwiftUI view per piece.
struct DynamicIslandConfetti: View {
    var originX: CGFloat
    var originY: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            ConfettiEmitter(origin: CGPoint(x: originX, y: originY))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct ConfettiEmitter: UIViewRepresentable {
    var origin: CGPoint

    func makeUIView(context: Context) -> ConfettiEmitterView {
        ConfettiEmitterView()
    }

    func updateUIView(_ view: ConfettiEmitterView, context: Context) {
        view.origin = origin
        view.setNeedsLayout()
    }

    static func dismantleUIView(_ view: ConfettiEmitterView, coordinator: ()) {
        view.stop()
    }
}

final class ConfettiEmitterView: UIView {
    var origin = CGPoint.zero
    private(set) var emitter: CAEmitterLayer?
    private var stopEmission: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        if emitter == nil { start() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Keep particle coordinates in the view's coordinate space.
        emitter?.position = .zero
        emitter?.emitterPosition = origin
        // Spread across the toast's width from the first visible frame. A narrow
        // origin + an ease-in trajectory previously fanned out only after fading.
        emitter?.emitterSize = CGSize(width: max(0, bounds.width - 48), height: 1)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() }
        else { setNeedsLayout() }
    }

    private func start() {
        let emitter = CAEmitterLayer()
        emitter.emitterShape = .line
        emitter.emitterMode = .surface
        emitter.renderMode = .unordered
        emitter.emitterCells = Self.textures.map { texture in
            let cell = CAEmitterCell()
            cell.contents = texture
            cell.birthRate = 20
            cell.lifetime = 4.5
            // A line emitter's surface normals can bias launch velocity sideways.
            // Start at rest and let gravity produce a strictly vertical fall.
            cell.velocity = 0
            cell.velocityRange = 0
            cell.emissionLongitude = .pi / 2
            cell.emissionRange = 0
            cell.xAcceleration = 0
            cell.yAcceleration = 130
            cell.spin = 3
            cell.spinRange = 6
            cell.scaleRange = 0.25
            cell.alphaSpeed = -0.22
            return cell
        }
        emitter.beginTime = CACurrentMediaTime()
        layer.addSublayer(emitter)
        self.emitter = emitter
        let work = DispatchWorkItem { [weak self] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self?.emitter?.birthRate = 0
            CATransaction.commit()
        }
        stopEmission = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func stop() {
        stopEmission?.cancel()
        stopEmission = nil
        emitter?.removeFromSuperlayer()
        emitter = nil
    }

    private static let textures: [CGImage] = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return [UIColor.systemOrange, .systemYellow, .systemPink, .systemBlue, .systemGreen, .systemPurple].compactMap { color in
            UIGraphicsImageRenderer(size: CGSize(width: 5, height: 8), format: format).image { _ in
                color.setFill()
                UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 5, height: 8), cornerRadius: 1).fill()
            }.cgImage
        }
    }()
}

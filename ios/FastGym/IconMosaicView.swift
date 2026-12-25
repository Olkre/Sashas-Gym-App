import QuartzCore
import UIKit

/// Draws an image the way ASCII art does, but with exercise icons instead of
/// characters. The image is sampled on a grid; dark, solid cells get large
/// icons with a lot of ink and light cells get small, sparse ones, like a
/// halftone. Icons are colored along a diagonal gradient around the accent
/// hue. Cells under `accentMask` (the chrome S on the dumbbell, which is too fine to
/// survive sampling) are drawn in the text color so they stand out.
///
/// `play` decodes the picture in a diagonal wave: each cell flickers through a
/// few random icons, then settles on its own. Dragging over it leaves a wake:
/// icons right under the finger swap and swell in their own color, then slowly
/// ease back, while rings spread from the finger and push the rest outward.
@MainActor
final class IconMosaicView: UIView {
    /// How the icons are colored.
    enum Coloring: Int, CaseIterable {
        /// A diagonal sweep from a little below the accent hue to a little above.
        case gradient
        /// The text color only, shaded by size and opacity; the S in the accent.
        case ink
        /// Dark areas in the text color, light areas in the accent.
        case duotone
        /// Each icon in its equipment color, like the exercise form uses.
        case equipment
        /// The full color wheel across the picture.
        case spectrum
    }

    var coloring: Coloring = .gradient {
        didSet {
            guard coloring != oldValue else { return }
            builtSize = .zero
            setNeedsLayout()
        }
    }

    private let source: UIImage
    private let columns: Int
    private let iconNames: [String]
    private let accentMask: UIImage?

    private struct Cell {
        let layer: CALayer
        let icon: Int
        /// Index into `sets`: 0 is the text color, the rest the gradient.
        let set: Int
        let opacity: Float
        let start: CFTimeInterval
        let center: CGPoint
    }

    private var cells: [Cell] = []
    /// Icons sorted from least to most ink.
    private var ramp: [Int] = []
    /// Each icon rendered once per color.
    private var sets: [[CGImage]] = []
    /// For equipment coloring: each icon's set.
    private var iconSets: [Int] = []
    private var builtSize: CGSize = .zero
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var playing = false
    /// `play` came before the grid was laid out; run it once it is.
    private var pendingPlay = false

    /// How long one cell flickers before it settles.
    private let flicker: CFTimeInterval = 0.24
    /// How long the wave takes to cross the grid.
    private let sweep: CFTimeInterval = 0.75

    /// `accentMask` is an image the same frame as `image` whose opaque
    /// pixels mark the accent cells.
    init(image: UIImage, columns: Int, icons: [String], accentMask: UIImage? = nil) {
        source = image
        self.columns = columns
        iconNames = icons
        self.accentMask = accentMask
        super.init(frame: .zero)
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: IconMosaicView, _) in
            view.builtSize = .zero
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.size != builtSize else { return }
        builtSize = bounds.size
        build()
        if pendingPlay {
            play()
        } else if playing {
            finish()
        } else {
            hideAll()
        }
    }

    // MARK: - Playback

    func reset() {
        stopLink()
        playing = false
        pendingPlay = false
        energy = Array(repeating: 0, count: cells.count)
        offsets = Array(repeating: .zero, count: cells.count)
        velocities = offsets
        finger = nil
        hideAll()
    }

    func play() {
        playing = true
        pendingPlay = cells.isEmpty
        if pendingPlay { return }
        if UIAccessibility.isReduceMotionEnabled {
            finish()
            alpha = 0
            UIView.animate(withDuration: 0.3) { self.alpha = 1 }
            return
        }
        hideAll()
        startTime = CACurrentMediaTime()
        introRunning = true
        startLink()
        #if DEBUG
        // -FastGymMosaicScriptedDrag YES drags a finger across after the intro.
        if UserDefaults.standard.bool(forKey: "FastGymMosaicScriptedDrag") { scriptedDrag() }
        #endif
    }

    #if DEBUG
    private func scriptedDrag() {
        let path = (0...40).map { i -> CGPoint in
            let t = CGFloat(i) / 40
            return CGPoint(x: bounds.width * (0.15 + 0.6 * t), y: bounds.height * (0.35 + 0.2 * t))
        }
        for (i, point) in path.enumerated() {
            let state: UIGestureRecognizer.State = i == 0 ? .began : i == path.count - 1 ? .ended : .changed
            // Pause in the middle so the push shows while the finger rests.
            let time = 1.2 + Double(i) * 0.03 + (i > 20 ? 0.8 : 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in self?.drag(state, at: point) }
        }
    }
    #endif

    // MARK: - The wake

    /// Called when a drag over the mosaic starts.
    var onInteract: (() -> Void)?
    /// How far from the finger, in cells, icons swap and swell. Keep it small:
    /// a wider radius makes most of the picture flicker at once.
    private let swapReach: CGFloat = 1.4
    /// At most this many icons are stirred by the finger at once.
    private let swapCount = 4
    /// How strongly each cell is stirred, 0 when at rest.
    private var energy: [Double] = []
    private var introRunning = false
    private var lastTick: CFTimeInterval = 0
    private lazy var wake: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        pan.cancelsTouchesInView = false
        return pan
    }()

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        drag(pan.state, at: pan.location(in: self))
    }

    private func drag(_ state: UIGestureRecognizer.State, at point: CGPoint) {
        if state == .began { onInteract?() }
        guard playing, !cells.isEmpty, !UIAccessibility.isReduceMotionEnabled else { return }
        switch state {
        case .began:
            finger = point
            shockwave(from: point, strength: 0.5)
        case .changed:
            finger = point
        default:
            // Letting go knocks everything back out once more, then it all
            // springs home.
            finger = nil
            shockwave(from: point, strength: 1)
        }
        if let finger {
            // Only the few icons closest to the finger swap; the wider push
            // below still moves the rest.
            let reach = bounds.width / CGFloat(columns) * swapReach
            let nearest = cells.indices
                .map { (index: $0, distance: hypot(cells[$0].center.x - finger.x, cells[$0].center.y - finger.y)) }
                .filter { $0.distance < reach }
                .sorted { $0.distance < $1.distance }
                .prefix(swapCount)
            for (index, distance) in nearest.map({ ($0.index, $0.distance) }) {
                energy[index] = max(energy[index], Double(1 - distance / reach))
            }
        }
        startLink()
    }

    // MARK: - Push and spring

    /// Where the finger is while it's down. Icons near it are pushed away.
    private var finger: CGPoint?
    /// Each icon's push away from home, and how fast it is moving.
    private var offsets: [CGVector] = []
    private var velocities: [CGVector] = []
    /// Icons were away from home last frame.
    private var displaced = false

    /// Spring that pulls each icon home: stiffness and damping (a little
    /// under critical, so icons overshoot once and settle).
    private let stiffness: CGFloat = 110
    private var damping: CGFloat { 2 * 0.62 * stiffness.squareRoot() }

    /// Kicks icons outward from `point`, strongest close in.
    private func shockwave(from point: CGPoint, strength: CGFloat) {
        let cell = bounds.width / CGFloat(columns)
        let radius = cell * 9
        for (index, item) in cells.enumerated() {
            let dx = item.center.x + offsets[index].dx - point.x, dy = item.center.y + offsets[index].dy - point.y
            let distance = max(hypot(dx, dy), 0.001)
            guard distance < radius else { continue }
            let falloff = pow(1 - distance / radius, 1.6)
            let kick = cell * 26 * strength * falloff
            velocities[index].dx += dx / distance * kick
            velocities[index].dy += dy / distance * kick
        }
    }

    /// Moves every icon one frame: pushed by the finger, pulled home by its
    /// spring. Returns whether anything is still moving.
    private func pushField(dt: CGFloat) -> Bool {
        let cell = bounds.width / CGFloat(columns)
        let reach = cell * 4.2
        // Strong enough to clear a hole a couple of cells wide under the finger.
        let force = stiffness * cell * 2.6
        var moving = finger != nil
        for index in cells.indices {
            var offset = offsets[index], velocity = velocities[index]
            var ax = -stiffness * offset.dx - damping * velocity.dx
            var ay = -stiffness * offset.dy - damping * velocity.dy
            if let finger {
                let dx = cells[index].center.x + offset.dx - finger.x
                let dy = cells[index].center.y + offset.dy - finger.y
                let distance = max(hypot(dx, dy), 0.001)
                if distance < reach {
                    let push = force * pow(1 - distance / reach, 2)
                    ax += dx / distance * push
                    ay += dy / distance * push
                }
            }
            velocity.dx += ax * dt
            velocity.dy += ay * dt
            offset.dx += velocity.dx * dt
            offset.dy += velocity.dy * dt
            if abs(offset.dx) + abs(offset.dy) < 0.05, abs(velocity.dx) + abs(velocity.dy) < 0.5 {
                offset = .zero
                velocity = .zero
            } else {
                moving = true
            }
            offsets[index] = offset
            velocities[index] = velocity
        }
        return moving
    }

    private func startLink() {
        guard link == nil else { return }
        lastTick = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        let now = CACurrentMediaTime()
        let t = now - startTime
        let dt = min(now - lastTick, 0.05)
        lastTick = now
        // Small sub-steps keep the spring steady when a frame runs long.
        var moving = false
        let steps = max(Int((dt / 0.008).rounded(.up)), 1)
        for _ in 0..<steps { moving = pushField(dt: CGFloat(dt) / CGFloat(steps)) }
        let wasDisplaced = displaced
        displaced = moving
        var busy = moving || wasDisplaced
        var introBusy = false
        let cellSize = bounds.width / CGFloat(columns)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, cell) in cells.enumerated() {
            let local = introRunning ? t - cell.start : .infinity
            if local < 0 {
                cell.layer.opacity = 0
                introBusy = true
            } else if local < flicker {
                // A new random icon every ~50 ms, fading up as it goes.
                let frame = Int(local / 0.05)
                let pick = ramp[abs((cell.icon &* 31 &+ frame &* 17) % ramp.count)]
                cell.layer.contents = sets[setFor(cell, pick)][pick]
                cell.layer.opacity = cell.opacity * Float(0.35 + 0.65 * local / flicker)
                introBusy = true
            }
            let offset = offsets[index]
            // Icons swell a touch the further they're pushed.
            let rippleSwell = min(hypot(offset.dx, offset.dy) / cellSize * 0.12, 0.3)
            if local < flicker {
                continue
            } else if energy[index] > 0 {
                // Stirred: swap icons, swell and brighten, then ease back.
                let e = energy[index]
                // A stirred icon swaps once, to its own fixed pick, and keeps it
                // until it settles. No timer, so nothing keeps flickering.
                let pick = ramp[abs(index &* 13 % ramp.count)]
                // Swapped icons keep the cell's own color so the picture holds.
                cell.layer.contents = sets[setFor(cell, pick)][pick]
                cell.layer.opacity = cell.opacity + Float(e) * (1 - cell.opacity)
                let grow = 1 + max(0.12 * CGFloat(e), rippleSwell)
                cell.layer.setAffineTransform(CGAffineTransform(translationX: offset.dx, y: offset.dy).scaledBy(x: grow, y: grow))
                energy[index] = max(e - dt * 0.75, 0)
                if energy[index] == 0 {
                    settle(cell)
                    cell.layer.setAffineTransform(CGAffineTransform(translationX: offset.dx, y: offset.dy)
                        .scaledBy(x: 1 + rippleSwell, y: 1 + rippleSwell))
                }
                busy = true
            } else {
                if local < flicker + 0.1 { settle(cell) }
                if moving || wasDisplaced {
                    let grow = 1 + rippleSwell
                    cell.layer.setAffineTransform(CGAffineTransform(translationX: offset.dx, y: offset.dy).scaledBy(x: grow, y: grow))
                }
            }
        }
        CATransaction.commit()
        if !introBusy, introRunning, t > sweep + 0.5 { introRunning = false }
        if !busy, !introRunning { stopLink() }
    }

    /// Equipment coloring follows whichever icon is showing.
    private func setFor(_ cell: Cell, _ icon: Int) -> Int {
        coloring == .equipment && cell.set != 0 ? iconSets[icon] : cell.set
    }

    private func settle(_ cell: Cell) {
        cell.layer.contents = sets[setFor(cell, cell.icon)][cell.icon]
        cell.layer.opacity = cell.opacity
    }

    private func finish() {
        stopLink()
        introRunning = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cells.forEach(settle)
        CATransaction.commit()
    }

    private func hideAll() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for cell in cells {
            cell.layer.opacity = 0
            cell.layer.setAffineTransform(.identity)
        }
        CATransaction.commit()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopLink()
            return
        }
        // Recentring the welcome pager can temporarily detach the visible artwork.
        if playing && introRunning { startLink() }
        // A drag on the mosaic stirs it instead of turning the page.
        if wake.view == nil { addGestureRecognizer(wake) }
        var ancestor = superview
        while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
        (ancestor as? UIScrollView)?.panGestureRecognizer.require(toFail: wake)
    }

    // MARK: - Building the grid

    private func build() {
        cells.forEach { $0.layer.removeFromSuperlayer() }
        cells = []
        defer {
            energy = Array(repeating: 0, count: cells.count)
            offsets = Array(repeating: .zero, count: cells.count)
            velocities = offsets
        }
        let size = bounds.width / CGFloat(columns)
        let rows = Int((bounds.height / size).rounded(.down))
        guard rows > 0 else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let ink = UIColor.label.resolvedColor(with: traitCollection)
        let accent = Theme.accent.resolvedColor(with: traitCollection)
        let palette: [UIColor]
        switch coloring {
        case .gradient: palette = gradient(around: accent, steps: 6)
        case .ink, .duotone: palette = [accent]
        case .equipment: palette = Self.equipment.map { $0.1.resolvedColor(with: traitCollection) }
        case .spectrum: palette = spectrum(steps: 10)
        }
        iconSets = iconNames.map { name in
            1 + (Self.equipment.firstIndex { $0.0.contains { name.contains($0) } } ?? Self.equipment.count - 1)
        }

        let images = iconNames.compactMap { UIImage(named: $0)?.withRenderingMode(.alwaysTemplate) }
        guard !images.isEmpty else { return }
        let iconSize = CGSize(width: size * 0.88, height: size * 0.88)
        sets = ([ink] + palette).map { color in images.map { render($0, color, iconSize, scale) } }
        let density = images.map { coverage(of: $0) }
        ramp = density.indices.sorted { density[$0] < density[$1] }

        let samples = sample(source, columns: columns, rows: rows)
        let mask = rows == columns ? accentMask.map { sample($0, columns: columns, rows: rows) } : nil
        let gridHeight = CGFloat(rows) * size
        let top = (bounds.height - gridHeight) / 2
        let diagonal = Double(columns + rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let (alpha, lum) = samples[row * columns + column]
                guard alpha > 0.15 else { continue }
                let bright = (mask?[row * columns + column].0 ?? 0) > 0.35
                // Dark, solid pixels carry the most ink; the lightest still get
                // a faint icon so the outline holds.
                let weight = bright ? 0.7 : Double(alpha) * min(max((0.85 - lum) / 0.8, 0), 1)
                // Nudge to a neighbouring icon now and then so big even areas
                // don't repeat the same one.
                let nudge = (row &* 7 &+ column &* 5 &+ (row * column) % 7) % 3 - 1
                let base = Int((weight * Double(ramp.count - 1)).rounded())
                let level = min(max(base + nudge * (bright ? 3 : 1), 0), ramp.count - 1)
                // Halftone: lighter cells get smaller icons.
                let dot = size * (bright ? 1 : 0.4 + 0.6 * weight)
                let layer = CALayer()
                layer.contentsScale = scale
                layer.contentsGravity = .resizeAspect
                layer.frame = CGRect(x: CGFloat(column) * size + (size - dot) / 2,
                                     y: top + CGFloat(row) * size + (size - dot) / 2, width: dot, height: dot)
                layer.opacity = 0
                self.layer.addSublayer(layer)
                let jitter = Double((row &* 7 &+ column &* 13) % 10) / 100
                let start = Double(row + column) / diagonal * sweep + jitter
                let hue = Double(row + column) / diagonal
                let set: Int
                switch coloring {
                case .gradient, .spectrum, .equipment:
                    set = bright ? 0 : 1 + min(Int(hue * Double(palette.count)), palette.count - 1)
                case .ink: set = bright ? 1 : 0
                case .duotone: set = bright || weight < 0.5 ? 1 : 0
                }
                cells.append(Cell(layer: layer, icon: ramp[level], set: set,
                                  opacity: Float(bright ? 1 : 0.5 + 0.5 * weight), start: start,
                                  center: CGPoint(x: layer.frame.midX, y: layer.frame.midY)))
            }
        }
    }

    /// Equipment groups by icon name, in the exercise form's colors. The last
    /// group catches everything else.
    private static let equipment: [([String], UIColor)] = [
        (["cable", "facepull", "pulldown"], .systemPurple),
        (["smith"], .systemTeal),
        (["barbell", "benchpress", "squat", "overheadpress", "bench"], .systemIndigo),
        (["machine", "legpress", "legcurl", "legextension", "pecdeck", "hip", "glute", "seated"], .systemOrange),
        (["bodyweight", "pullup", "dip", "bouldering", "hangs"], .systemBlue),
        (["stretch"], .systemMint),
        ([], .systemPink),
    ]

    /// The whole color wheel, kept rich enough to read on the page.
    private func spectrum(steps: Int) -> [UIColor] {
        let dark = traitCollection.userInterfaceStyle == .dark
        return (0..<steps).map { step in
            UIColor(hue: CGFloat(step) / CGFloat(steps), saturation: 0.75, brightness: dark ? 0.95 : 0.82, alpha: 1)
        }
    }

    /// Colors stepping from a little below the accent's hue to a little above
    /// it, kept rich enough to read on the page.
    private func gradient(around color: UIColor, steps: Int) -> [UIColor] {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let dark = traitCollection.userInterfaceStyle == .dark
        return (0..<steps).map { step in
            let t = CGFloat(step) / CGFloat(max(steps - 1, 1))
            var shifted = hue - 0.14 + 0.32 * t
            shifted -= floor(shifted)
            return UIColor(hue: shifted, saturation: max(saturation, 0.65),
                           brightness: dark ? max(brightness, 0.85) : min(max(brightness, 0.6), 0.85), alpha: 1)
        }
    }

    private func render(_ image: UIImage, _ color: UIColor, _ size: CGSize, _ scale: CGFloat) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.withTintColor(color).draw(in: aspectFit(image.size, in: CGRect(origin: .zero, size: size)))
        }.cgImage!
    }

    private func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        let scale = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1))
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }

    /// Share of a 24×24 square the icon covers.
    private func coverage(of image: UIImage) -> Double {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
            UIGraphicsPushContext(context)
            context.translateBy(x: 0, y: CGFloat(side))
            context.scaleBy(x: 1, y: -1)
            image.withTintColor(.black).draw(in: aspectFit(image.size, in: CGRect(x: 0, y: 0, width: side, height: side)))
            UIGraphicsPopContext()
        }
        return Double(pixels.reduce(0) { $0 + Int($1) }) / Double(side * side * 255)
    }

    /// Average alpha and luminance of each grid cell.
    private func sample(_ image: UIImage, columns: Int, rows: Int) -> [(Double, Double)] {
        let per = 6
        let width = columns * per, height = rows * per
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            guard let cg = image.cgImage,
                  let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            // Keep the image square and centred in the grid.
            let side = CGFloat(min(width, height))
            context.draw(cg, in: CGRect(x: (CGFloat(width) - side) / 2, y: (CGFloat(height) - side) / 2,
                                        width: side, height: side))
        }
        var result: [(Double, Double)] = []
        result.reserveCapacity(columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                var alpha = 0.0, light = 0.0
                for y in 0..<per {
                    for x in 0..<per {
                        // Memory rows run top-down for an upright draw.
                        let py = row * per + y
                        let i = (py * width + column * per + x) * 4
                        let a = Double(pixels[i + 3]) / 255
                        alpha += a
                        light += (0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1])
                                  + 0.0722 * Double(pixels[i + 2])) / 255
                    }
                }
                let count = Double(per * per)
                let a = alpha / count
                // Premultiplied, so divide the light back out by coverage.
                result.append((a, a > 0 ? min(light / count / a, 1) : 0))
            }
        }
        return result
    }
}

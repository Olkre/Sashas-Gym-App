import SwiftUI

/// What the designs show for the current moment of a scrub.
struct ScrubSnapshot {
    var unit: ScrubUnit
    var model: SensitivityModel
    var value: Double
    var position: Double
    var step: Double
    var level: Int
    var band: Int
    var rowBand: Int
    var speed: Double
    var speedThresholds: [Double]
    var rate: Double
    var travel: Double
    /// −1 dragging down, 1 up, 0 still.
    var lean: Double
    var overshoot: Double
    /// Where each height band begins relative to the touch, and what it does.
    var bandStarts: [Double]
    var bandLabels: [String]
    var depth: Double
    var bothDirections: Bool
    var steps: [Double]

    init(_ engine: ScrubEngine, lean: Double) {
        unit = engine.unit
        model = engine.model
        value = engine.value
        position = engine.position
        step = engine.step
        level = engine.level
        band = engine.band
        rowBand = engine.rowBand
        speed = engine.speed
        speedThresholds = engine.speedThresholds
        rate = engine.rate
        travel = engine.travelPerStep
        self.lean = lean
        overshoot = engine.overshoot
        bandStarts = (0..<engine.bandCount).map { engine.bandStart($0) }
        bandLabels = engine.bandLabels
        depth = engine.depth
        bothDirections = engine.tuning.bothDirections
        steps = engine.steps
    }

    var valueText: String { unit.format(value) }
    var stepText: String { unit.format(step) }
    /// Rubber-band offset past an end.
    var stretch: Double { 10 * tanh(overshoot / 60) }
}

extension ScrubUnit {
    /// The widest text a value with as many whole digits can reach with
    /// these steps, so a box sized for it keeps its width when 135 becomes
    /// 137.5 (and leaves no room for decimals the steps never make).
    func widestText(near value: Double, steps: [Double]) -> String {
        let whole = String(repeating: "8", count: String(Int(max(0, value).rounded(.down))).count)
        func fraction(_ step: Double) -> Double { step - step.rounded(.down) }
        if steps.contains(where: { [0.25, 0.75].contains(fraction($0)) }) { return whole + ".75" }
        if steps.contains(where: { fraction($0) == 0.5 }) { return whole + ".5" }
        return whole
    }
}

/// Fast Gym's `fitnessRulerAccent`: deep orange in light mode, bright in dark.
let scrubAccent = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.51, blue: 0.12, alpha: 1)
        : UIColor(red: 0.72, green: 0.31, blue: 0, alpha: 1)
})

/// Demo mode's look: in dark mode a black page with grey cards; light mode
/// keeps Fast Gym's colours.
let demoPageBackground = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? .black
        : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
})
let demoCardBackground = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : .white })

/// Darkens the popup's glass in dark mode so it reads as a deep smoked
/// panel rather than light grey; light mode keeps the plain glass.
let popupGlassTint = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.6) : .clear
})

private extension View {
    @ViewBuilder
    func scrubGlass(in shape: some Shape, tint: Color = .clear) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            background {
                shape.fill(.regularMaterial)
                    .overlay { shape.fill(tint) }
            }
        }
    }
}

/// Fast Gym's set card (`fitnessRulerBackground`) and page (`Theme.pageBackground`).
let setCardBackground = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
let pageBackground = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1)
        : UIColor(red: 0xED / 255.0, green: 0xED / 255.0, blue: 0xEB / 255.0, alpha: 1)
})

// MARK: - Ruler

/// A tape sliding under the current value, in one of two looks.
///
/// The default follows the iPhone's Camera Control zoom: one tick per step at
/// a fixed spacing, laid out from the current value. Changing the step
/// (moving the finger down a lane) zooms around the current tick, which
/// stays put. The current value's tick is the accent
/// one, and each tick it leaves lights up tall, then fades.
///
/// `legacy` is the earlier Fast Gym ruler: real values with labels, a needle
/// below the tape, zooming smoothly to the new scale when the step changes.
struct ScrubRuler: View {
    var unit: ScrubUnit
    var step: Double
    var position: Double
    /// The snapped value; the camera tape is laid out from it.
    var value: Double? = nil
    var legacy = false

    @State private var from: Double?
    @State private var mix: Double = 1
    @State private var open = false
    /// When the main line last passed each tick, keyed like the canvas keys.
    @State private var passed: [Double: TimeInterval] = [:]
    @State private var lastPass: TimeInterval = 0

    /// How long a passed tick stays lit, then how long it takes to fade.
    static let wakeHold = 0.1
    static let wakeFade = 0.5

    var body: some View {
        Group {
            if legacy {
                RulerCanvas(unit: unit, from: from ?? step, to: step, position: position, mix: mix)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.28),
                                                 .init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .bottom) {
                        Capsule().fill(scrubAccent).frame(width: 3, height: 22).offset(y: 2)
                    }
            } else {
                cameraStrip
            }
        }
        .onChange(of: step) { old, _ in
            // The camera tape's grid moves with the step, so its wake starts over.
            passed = [:]
            // Start from wherever the last zoom had got to.
            from = mix < 0.5 ? (from ?? old) : old
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { mix = 0 }
            withAnimation(.smooth(duration: 0.34)) { mix = 1 }
        }
        .onChange(of: position) { old, new in
            guard !legacy, old != new else { return }
            markPassed(from: old, to: new)
        }
        // Clear the wake once it has faded, so the timeline can pause.
        .task(id: lastPass) {
            guard lastPass > 0 else { return }
            try? await Task.sleep(for: .seconds(Self.wakeHold + Self.wakeFade + 0.05))
            if !Task.isCancelled { passed = [:] }
        }
    }

    private func markPassed(from old: Double, to new: Double) {
        // Ticks sit one step apart, counted from the current value.
        let spacing = step
        let anchor = value ?? position
        let low = min(old, new), high = max(old, new)
        // Every tick between the two positions, including the one just left.
        var value = anchor + ((low - anchor) / spacing).rounded(.up) * spacing
        let now = Date.timeIntervalSinceReferenceDate
        var count = 0
        while value <= high + 1e-9, count < 400 {
            passed[(value * 1000).rounded() / 1000] = now
            value += spacing
            count += 1
        }
        if count > 0 { lastPass = now }
    }

    private var cameraStrip: some View {
        TimelineView(.animation(paused: passed.isEmpty)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let wake = passed.compactMapValues { time -> Double? in
                let age = now - time - Self.wakeHold
                if age <= 0 { return 1 }
                let fade = 1 - age / Self.wakeFade
                return fade > 0 ? fade * fade : nil
            }
            CameraTape(unit: unit, from: from ?? step, to: step, mix: mix, position: position,
                       value: value ?? (position / step).rounded() * step, wake: wake)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3),
                                             .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .opacity(open ? 1 : 0)
                .scaleEffect(x: open ? 1 : 0.3)
        }
        .onAppear {
            withAnimation(.spring(duration: 0.42, bounce: 0.22)) { open = true }
        }
    }
}

/// The camera-style tape: one tick per step at a fixed spacing, laid out
/// from the current value. When the step changes it zooms around the current
/// tick, which stays put: the old ticks squeeze in (or spread out) and fade
/// while the new ones settle into the usual spacing.
private struct CameraTape: View, Animatable {
    var unit: ScrubUnit
    var from: Double
    var to: Double
    var mix: Double
    var position: Double
    var value: Double
    /// How lit each passed tick still is (0–1), by tick key.
    var wake: [Double: Double]

    nonisolated var animatableData: Double {
        get { mix }
        set { mix = newValue }
    }

    /// Points between ticks once the zoom settles, the same for every step.
    static let spacing = 12.0
    /// Every tick shares a width; lit ticks and the current one share a height.
    static let tickWidth = 2.0
    static let litHeight = 20.0
    /// The accent tick is a touch bolder, since orange reads lighter than black.
    static let currentWidth = 2.4

    private struct Tick {
        var rest: Double
        var strong: Bool
        var alpha: Double
    }

    var body: some View {
        Canvas { context, size in
            let t = min(max(mix, 0), 1)
            let center = size.width / 2
            let baseline = size.height - 2
            // Points per unit of value, eased in log space so the zoom feels even.
            let oldScale = Self.spacing / from
            let newScale = Self.spacing / to
            let scale = exp(log(oldScale) + (log(newScale) - log(oldScale)) * t)
            // Where the finger is between steps, kept as the same share of a
            // tick through the zoom so the tape doesn't slide.
            let shift = (position - value) / to * Self.spacing

            func grid(_ step: Double) -> [Double: (rest: Double, strong: Bool)] {
                var result: [Double: (rest: Double, strong: Bool)] = [:]
                let reach = min(300, Int((center + abs(shift)) / (step * scale)) + 2)
                for index in -reach...reach {
                    let tick = value + Double(index) * step
                    guard tick >= unit.minimum - 1e-6, tick <= unit.maximum + 1e-6 else { continue }
                    // Round multiples of the step stand out when the tape lands on them.
                    let labeled = tick.isMultiple(of: step * 10)
                    result[(tick * 1000).rounded() / 1000] = (labeled ? 16 : 12, labeled || tick.isMultiple(of: step * 5))
                }
                return result
            }

            let before = from == to ? [:] : grid(from)
            let after = grid(to)
            var ticks: [Double: Tick] = [:]
            for (key, tick) in after {
                if let old = before[key] {
                    // On both grids: the line stays and eases to its new look.
                    ticks[key] = Tick(rest: old.rest + (tick.rest - old.rest) * t, strong: tick.strong || old.strong, alpha: 1)
                } else {
                    ticks[key] = Tick(rest: tick.rest, strong: tick.strong, alpha: t)
                }
            }
            for (key, tick) in before where after[key] == nil {
                // Leaving ticks fade a little faster than new ones arrive.
                ticks[key] = Tick(rest: tick.rest, strong: tick.strong, alpha: (1 - t) * (1 - t))
            }

            let current = (value * 1000).rounded() / 1000
            for (key, tick) in ticks where tick.alpha > 0.01 {
                let x = center + (key - value) * scale - shift
                guard x > -4, x < size.width + 4 else { continue }
                let isCurrent = key == current
                let lit = isCurrent ? 1 : (wake[key] ?? 0)
                let height = tick.rest + (Self.litHeight - tick.rest) * lit
                let width = isCurrent ? Self.currentWidth : Self.tickWidth
                let rect = CGRect(x: x - width / 2, y: baseline - height, width: width, height: height)
                let path = Path(roundedRect: rect, cornerRadius: width / 2)
                if isCurrent {
                    context.fill(path, with: .color(scrubAccent))
                } else {
                    let base = tick.strong ? 0.55 : 0.22
                    context.fill(path, with: .color(.primary.opacity((base + (0.9 - base) * lit) * tick.alpha)))
                }
            }
        }
    }
}

/// The legacy ruler: real values, zooming between step sizes.
private struct RulerCanvas: View, Animatable {
    var unit: ScrubUnit
    var from: Double
    var to: Double
    var position: Double
    var mix: Double

    nonisolated var animatableData: Double {
        get { mix }
        set { mix = newValue }
    }

    private struct Tick {
        var height: Double
        var alpha: Double
        var strong: Bool
    }

    var body: some View {
        Canvas { context, size in
            let old = unit.ruler(step: from)
            let new = unit.ruler(step: to)
            let t = min(max(mix, 0), 1)
            // Points per unit of value, eased in log space so the zoom feels even.
            let oldScale = old.spacing / old.unit
            let newScale = new.spacing / new.unit
            let scale = exp(log(oldScale) + (log(newScale) - log(oldScale)) * t)
            let center = size.width / 2
            let halfRange = center / scale + max(old.unit, new.unit)

            func ticks(_ spec: (unit: Double, spacing: Double, tall: Double, label: Double, offset: Double)) -> [Double: (Double, Bool)] {
                var result: [Double: (Double, Bool)] = [:]
                var value = ((position - halfRange) / spec.unit).rounded(.down) * spec.unit
                while value <= position + halfRange {
                    if value >= unit.minimum - 1e-6, value <= unit.maximum + 1e-6 {
                        let labeled = value >= spec.offset && (value - spec.offset).isMultiple(of: spec.label)
                        let tall = value.isMultiple(of: spec.tall)
                        let key = (value * 1000).rounded() / 1000
                        result[key] = (labeled ? 14 : (tall ? 9 : 5), labeled)
                    }
                    value += spec.unit
                }
                return result
            }

            let before = from == to ? [:] : ticks(old)
            let after = ticks(new)
            var merged: [Double: Tick] = [:]
            for (value, tick) in after {
                if let gone = before[value] {
                    // On both scales: the line stays and eases to its new height.
                    merged[value] = Tick(height: gone.0 + (tick.0 - gone.0) * t, alpha: 1, strong: tick.1 || gone.1)
                } else {
                    merged[value] = Tick(height: tick.0 * t, alpha: t, strong: tick.1)
                }
            }
            for (value, tick) in before where after[value] == nil {
                merged[value] = Tick(height: tick.0 * (1 - t), alpha: 1 - t, strong: tick.1)
            }

            for (value, tick) in merged where tick.height > 0.3 {
                let x = center + (value - position) * scale
                guard x > -20, x < size.width + 20 else { continue }
                // A label shown on only one scale fades on its own.
                let isLabelNow = after[value]?.1 ?? false
                let wasLabel = before[value]?.1 ?? false
                let rect = CGRect(x: x - 0.75, y: size.height - tick.height, width: 1.5, height: tick.height)
                let strong = tick.height > 11
                context.fill(Path(roundedRect: rect, cornerRadius: 0.75),
                             with: .color(.secondary.opacity((strong ? 1 : 0.5) * tick.alpha)))
                let labelAlpha: Double = from == to ? (isLabelNow ? 1 : 0)
                    : (isLabelNow && wasLabel ? 1 : isLabelNow ? t : wasLabel ? 1 - t : 0)
                if labelAlpha > 0.01 {
                    let text = Text(unit.format(value)).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    var layer = context
                    layer.opacity = labelAlpha
                    layer.draw(text, at: CGPoint(x: x, y: size.height - 14 - 9 + (1 - labelAlpha) * 4), anchor: .center)
                }
            }
        }
    }
}

// MARK: - Pieces

/// A glow on one side of a card while holding at that screen edge keeps
/// stepping. Each side has its own, growing in from its edge and fading out
/// in place, so it never slides across.
struct EdgeGlow: View {
    /// −1 left, 1 right, 0 none.
    var edge: Double
    var width: Double

    var body: some View {
        ZStack {
            side(left: true, on: edge < 0)
            side(left: false, on: edge > 0)
        }
        .allowsHitTesting(false)
    }

    private func side(left: Bool, on: Bool) -> some View {
        let anchor: UnitPoint = left ? .leading : .trailing
        return LinearGradient(colors: [scrubAccent.opacity(0.32), scrubAccent.opacity(0)],
                              startPoint: anchor, endPoint: left ? .trailing : .leading)
            .frame(width: width)
            .scaleEffect(x: on ? 1 : 0.2, anchor: anchor)
            .opacity(on ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
            .animation(on ? .smooth(duration: 0.28) : .easeOut(duration: 0.22), value: on)
    }
}

/// A number that animates its changes in one of the `TextAnimation` styles.
struct AnimatedNumber: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var text: String
    var value: Double
    var font: Font
    var color: Color = scrubAccent
    var style: TextAnimation
    /// 1 counting up, −1 down (0 counts as up).
    var direction: Double = 0

    var body: some View {
        switch reduceMotion && style == .roll ? .fade : style {
        case .roll:
            label(text)
                .contentTransition(.numericText(value: value))
                .animation(.snappy(duration: 0.14), value: text)
        case .fade:
            label(text)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.12), value: text)
        case .instant:
            label(text)
                .transaction { $0.animation = nil }
        case .slide, .blur:
            ZStack {
                label(text)
                    .id(text)
                    .transition(swap)
            }
            .animation(style == .slide ? .snappy(duration: 0.18) : .easeOut(duration: 0.16), value: text)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(font).foregroundStyle(color)
    }

    private var swap: AnyTransition {
        let up = direction >= 0
        if style == .slide {
            return .asymmetric(
                insertion: .offset(y: up ? 12 : -12).combined(with: .opacity),
                removal: .offset(y: up ? -12 : 12).combined(with: .opacity))
        }
        return .modifier(active: BlurSwap(amount: 1), identity: BlurSwap(amount: 0))
    }
}

private struct BlurSwap: ViewModifier {
    var amount: Double
    func body(content: Content) -> some View {
        content
            .blur(radius: 6 * amount)
            .scaleEffect(1 - 0.12 * amount)
            .opacity(1 - amount)
    }
}

private struct BigValue: View {
    var snapshot: ScrubSnapshot
    var size: Double = 36
    var pop: Double
    var steady = true
    var animation: TextAnimation = .instant
    /// The number flying up from the pill; this one shows once it lands.
    var flight: Double = 1
    var onNumberFrame: (CGRect) -> Void = { _ in }

    var body: some View {
        let font = Font.system(size: size, weight: .bold, design: .rounded).monospacedDigit()
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            ZStack(alignment: .trailing) {
                if steady {
                    Text(snapshot.unit.widestText(near: snapshot.value, steps: snapshot.steps)).font(font).hidden()
                }
                AnimatedNumber(text: snapshot.valueText, value: snapshot.value, font: font,
                               style: animation, direction: snapshot.lean)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("popup")) } action: { onNumberFrame($0) }
            }
            Text(snapshot.unit.label)
                .font(.system(size: size * 0.47, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .modifier(Landed(progress: flight))
        .scaleEffect(pop)
    }
}

private struct StepHint: View {
    var text: String
    var lit: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(lit ? AnyShapeStyle(scrubAccent) : AnyShapeStyle(.tertiary))
            .contentTransition(.numericText())
            .animation(.easeOut(duration: 0.18), value: lit)
            .animation(.spring(duration: 0.35, bounce: 0.4), value: text)
    }
}

/// Hides the popup's own number until the one flying up from the pill lands.
private struct Landed: ViewModifier, Animatable {
    var progress: Double
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content.opacity(progress >= 0.5 ? 1 : 0)
    }
}

/// The number on its way from the pill to the popup: it rises along the
/// path and grows from the pill's size to the popup's, then hands over.
struct FlyingNumber: View, Animatable {
    var progress: Double
    var text: String
    var unit: String
    var from: CGPoint
    var to: CGPoint
    /// Font size at the popup; the flight starts at `startScale` of it.
    var size: Double
    var startScale: Double
    /// Shown until it lands; the popup's own number takes over then.
    var flying: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = progress
        if flying {
            // The number is the anchor; the unit rides along on its baseline.
            Text(text)
                .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(scrubAccent)
                .fixedSize()
                .overlay(alignment: Alignment(horizontal: .trailing, vertical: .lastTextBaseline)) {
                    Text(unit)
                        .font(.system(size: size * 0.47, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .alignmentGuide(.trailing) { $0[.leading] - 4 }
                        .opacity(p)
                }
                .scaleEffect(startScale + (1 - startScale) * p)
                .position(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p)
        }
    }
}

// MARK: - Designs

/// The floating part of each design (the pill-only design has none).
struct ScrubOverlay: View {
    var design: ScrubDesign
    var snapshot: ScrubSnapshot
    var pop: Double
    var width: Double
    var display = ScrubDisplay()
    /// −1 while holding at the left screen edge keeps stepping, 1 at the right.
    var edge: Double = 0
    /// Progress of the number flying up from the pill (1 = landed).
    var flight: Double = 1
    /// Where the big number sits, in the popup's own space.
    var onNumberFrame: (CGRect) -> Void = { _ in }

    /// Point size of the big number in each design.
    static func numberSize(for design: ScrubDesign) -> Double {
        switch design {
        case .bubble: 32
        case .detailed: 34
        default: 36
        }
    }

    static func size(for design: ScrubDesign, width: Double) -> CGSize {
        switch design {
        case .pill: .zero
        case .bubble: CGSize(width: 150, height: 60)
        case .hints: CGSize(width: 256, height: 64)
        case .ruler: CGSize(width: 256, height: 112)
        case .detailed: CGSize(width: width, height: 196)
        }
    }

    var body: some View {
        let size = Self.size(for: design, width: width)
        Group {
            switch design {
            case .pill:
                EmptyView()
            case .bubble:
                BigValue(snapshot: snapshot, size: 32, pop: pop, steady: display.steadyWidth, animation: display.popupTextAnimation, flight: flight, onNumberFrame: onNumberFrame)
            case .hints:
                valueWithHints
            case .ruler:
                VStack(spacing: 6) {
                    valueWithHints
                    ScrubRuler(unit: snapshot.unit, step: snapshot.step, position: snapshot.position, value: snapshot.value, legacy: display.legacyRuler)
                        .frame(height: 36)
                        .padding(.horizontal, 12)
                }
                .padding(.vertical, 12)
            case .detailed:
                DetailedPanel(snapshot: snapshot, legacyRuler: display.legacyRuler, pop: pop, steady: display.steadyWidth, animation: display.popupTextAnimation, flight: flight, onNumberFrame: onNumberFrame)
            }
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("popup"))
        .offset(x: snapshot.stretch)
        .scrubGlass(in: RoundedRectangle(cornerRadius: design == .bubble ? 30 : 28), tint: popupGlassTint)
        // That side of the popup glows while the edge keeps stepping.
        .overlay {
            EdgeGlow(edge: edge, width: min(64, size.width / 3))
                .clipShape(.rect(cornerRadius: design == .bubble ? 30 : 28))
        }
    }

    private var valueWithHints: some View {
        ZStack {
            BigValue(snapshot: snapshot, pop: pop, steady: display.steadyWidth, animation: display.popupTextAnimation, flight: flight, onNumberFrame: onNumberFrame)
            if display.stepHints {
                HStack {
                    StepHint(text: "−\(snapshot.stepText)", lit: snapshot.lean < 0)
                    Spacer()
                    StepHint(text: "+\(snapshot.stepText)", lit: snapshot.lean > 0)
                }
                .padding(.horizontal, 18)
                .transition(.opacity)
            }
        }
    }
}

private struct DetailedPanel: View {
    var snapshot: ScrubSnapshot
    var legacyRuler = false
    var pop: Double
    var steady = true
    var animation: TextAnimation = .instant
    var flight: Double = 1
    var onNumberFrame: (CGRect) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                BigValue(snapshot: snapshot, size: 34, pop: pop, steady: steady, animation: animation, flight: flight, onNumberFrame: onNumberFrame)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("±\(snapshot.stepText) \(snapshot.unit.label)")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(scrubAccent)
                        .contentTransition(.numericText())
                    Text("\(Int(snapshot.travel)) pt per step")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            ScrubRuler(unit: snapshot.unit, step: snapshot.step, position: snapshot.position, value: snapshot.value, legacy: legacyRuler)
                .frame(height: 36)
            ladder
            meter
        }
        .padding(14)
    }

    /// Every step size, the current one filled.
    private var ladder: some View {
        HStack(spacing: 6) {
            if snapshot.model == .precision {
                ForEach(Array(precisionRates.enumerated()), id: \.offset) { index, rate in
                    chip(rate == 1 ? "×1" : "×\(ScrubUnit.kilograms.format(rate))", active: index == min(snapshot.band, precisionRates.count - 1))
                }
            } else {
                ForEach(Array(snapshot.steps.enumerated()), id: \.offset) { index, step in
                    chip(snapshot.unit.format(step), active: index == snapshot.level)
                }
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: snapshot.level)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: snapshot.band)
    }

    private func chip(_ text: String, active: Bool) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(active ? .white : .secondary)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(Capsule().fill(active ? scrubAccent : Color.secondary.opacity(0.12)))
    }

    /// Finger speed against the thresholds that unlock bigger steps.
    private var meter: some View {
        let top = (snapshot.speedThresholds.last ?? 1000) * 1.3
        return GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.12))
                Capsule().fill(scrubAccent.opacity(0.7))
                    .frame(width: max(6, min(1, snapshot.speed / top) * width))
                if snapshot.model.usesSpeed && snapshot.model != .acceleration {
                    ForEach(Array(snapshot.speedThresholds.enumerated()), id: \.offset) { _, threshold in
                        Rectangle().fill(.primary.opacity(0.35)).frame(width: 1.5)
                            .offset(x: threshold / top * width)
                    }
                }
            }
        }
        .frame(height: 6)
        .overlay(alignment: .trailing) {
            Text("\(Int(snapshot.speed)) pt/s")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .offset(y: 12)
        }
        .padding(.bottom, 10)
    }
}

// MARK: - Height lanes

/// The height bands shown while dragging, so it's clear where to slide for
/// each step, in one of a few styles.
struct HeightLanes: View {
    var snapshot: ScrubSnapshot
    /// The touch-down point's height, in the lanes' coordinates.
    var originY: Double
    var width: Double
    var style: LaneStyle = .rail
    var display = ScrubDisplay()
    /// Half the set card's height: the row's own lane is hidden under the
    /// card down to here, so it's drawn from just below it.
    var clearance: Double = 34

    /// The last lane has no bottom; draw it this tall.
    private let lastLane: Double = 96
    private let inset: Double = 14

    private var count: Int { snapshot.bandLabels.count }
    private var fingerY: Double { originY + snapshot.depth }

    private func span(_ index: Int) -> (top: Double, height: Double) {
        let starts = snapshot.bandStarts
        if index < snapshot.rowBand { return (starts[index] - lastLane, lastLane) }
        let bottom = index + 1 < starts.count ? starts[index + 1] : starts[index] + lastLane
        let top = index == snapshot.rowBand ? min(clearance, bottom - 20) : starts[index]
        return (top, bottom - top)
    }

    /// Lanes to draw: below the row, and above it too when counting both ways.
    private struct Lane: Identifiable {
        var index: Int
        var mirrored: Bool
        var id: Int { mirrored ? -index : index }
    }

    private var lanes: [Lane] {
        var result = (0..<count).map { Lane(index: $0, mirrored: false) }
        if snapshot.bothDirections { result += (1..<max(1, count)).map { Lane(index: $0, mirrored: true) } }
        return result
    }

    private func frame(_ index: Int, mirrored: Bool) -> (y: Double, height: Double) {
        let (top, height) = span(index)
        return (mirrored ? originY - top - height : originY + top, height)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch style {
            case .tag: tag
            case .dots: column(dots: true)
            case .rail: column(dots: false)
            case .labels: labels
            case .sheet: sheet
            }
        }
        .frame(width: width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(.smooth(duration: 0.2), value: snapshot.band)
    }

    // MARK: Pieces

    private func chip(_ text: String, current: Bool) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(current ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(current ? AnyShapeStyle(scrubAccent) : AnyShapeStyle(pageBackground.opacity(0.92))))
    }

    private var fingerDot: some View {
        Circle()
            .fill(scrubAccent)
            .frame(width: 7, height: 7)
            .offset(x: inset - 3.5, y: fingerY - 3.5)
    }

    // MARK: Styles

    /// Only the current step, riding with the finger, plus edge ticks.
    private var tag: some View {
        let chipX = display.tagInset
        // Ticks sit just inside the chip's leading edge.
        let tickX = max(4, chipX - 14)
        return ZStack(alignment: .topLeading) {
            if display.tagTicks {
                ForEach(lanes.filter { $0.index != snapshot.rowBand }, id: \.id) { lane in
                    let (y, height) = frame(lane.index, mirrored: lane.mirrored)
                    let aboveRow = lane.mirrored || lane.index < snapshot.rowBand
                    Capsule()
                        .fill(Color.primary.opacity(0.25))
                        .frame(width: 8, height: 2)
                        .offset(x: tickX, y: (aboveRow ? y + height : y) - 1)
                }
            }
            tagChip(snapshot.bandLabels[min(snapshot.band, count - 1)])
                .frame(height: 32)
                .offset(x: chipX, y: fingerY - 16)
        }
    }

    @ViewBuilder
    private func tagChip(_ text: String) -> some View {
        let label = Text(text)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        switch display.tagLook {
        case .glass:
            label.foregroundStyle(scrubAccent)
                .scrubGlass(in: Capsule())
        case .tinted:
            label.foregroundStyle(Color.white)
                .scrubGlass(in: Capsule(), tint: scrubAccent.opacity(0.85))
        case .filled:
            label.foregroundStyle(Color.white)
                .background(Capsule().fill(scrubAccent))
        }
    }

    /// Dots or a thin rail down the left edge, labelled only where you are.
    private func column(dots: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(lanes, id: \.id) { lane in
                let (y, height) = frame(lane.index, mirrored: lane.mirrored)
                let current = lane.index == snapshot.band
                ZStack(alignment: .leading) {
                    if dots {
                        Circle()
                            .fill(current ? AnyShapeStyle(scrubAccent) : AnyShapeStyle(Color.primary.opacity(0.22)))
                            .frame(width: current ? 10 : 6, height: current ? 10 : 6)
                            .background(Circle().fill(pageBackground).padding(-3))
                            .frame(width: 12)
                    } else {
                        Capsule()
                            .fill(current ? AnyShapeStyle(scrubAccent) : AnyShapeStyle(Color.primary.opacity(0.16)))
                            .frame(width: current ? 5 : 3)
                            .padding(.vertical, 2)
                            .frame(width: 12)
                    }
                    if current {
                        chip(snapshot.bandLabels[lane.index], current: true)
                            .offset(x: 18)
                            .transition(.opacity)
                    }
                }
                .frame(height: height)
                .offset(x: inset - 6, y: y)
            }
        }
    }

    /// Every label at its lane's height, nothing else.
    private var labels: some View {
        ZStack(alignment: .topLeading) {
            ForEach(lanes, id: \.id) { lane in
                let (y, height) = frame(lane.index, mirrored: lane.mirrored)
                chip(snapshot.bandLabels[lane.index], current: lane.index == snapshot.band)
                    .frame(height: height)
                    .offset(x: inset + 8, y: y)
            }
            fingerDot
        }
    }

    /// A soft sheet behind the lanes, hairlines between, current lane tinted.
    private var sheet: some View {
        ZStack(alignment: .topLeading) {
            backdrop(mirrored: false)
            if snapshot.bothDirections, count > 1 {
                backdrop(mirrored: true)
            } else if snapshot.rowBand > 0 {
                let (y, height) = frame(0, mirrored: false)
                backdrop(y: y, height: height, fadesUp: true)
            }
            ForEach(lanes, id: \.id) { lane in
                let (y, height) = frame(lane.index, mirrored: lane.mirrored)
                let current = lane.index == snapshot.band
                let nextToCurrent = current || lane.index - 1 == snapshot.band
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(scrubAccent.opacity(current ? 0.1 : 0))
                        .padding(.horizontal, inset - 2)
                        .padding(.vertical, 2)
                    if lane.index != snapshot.rowBand {
                        Rectangle()
                            .fill(Color.primary.opacity(nextToCurrent ? 0 : 0.08))
                            .frame(height: 0.5)
                            .frame(maxHeight: .infinity, alignment: lane.mirrored || lane.index < snapshot.rowBand ? .bottom : .top)
                            .padding(.horizontal, inset + 12)
                    }
                    chip(snapshot.bandLabels[lane.index], current: current)
                        .padding(.leading, inset + 8)
                }
                .frame(width: width, height: height)
                .offset(y: y)
            }
            fingerDot
        }
    }

    private func backdrop(mirrored: Bool) -> some View {
        let top = span(mirrored ? 1 : snapshot.rowBand).top
        let (lastTop, lastHeight) = span(count - 1)
        let height = lastTop + lastHeight - top
        return backdrop(y: mirrored ? originY - top - height : originY + top, height: height, fadesUp: mirrored)
    }

    private func backdrop(y: Double, height: Double, fadesUp: Bool) -> some View {
        Rectangle()
            .fill(pageBackground.opacity(0.94))
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82),
                                         .init(color: .clear, location: 1)],
                                 startPoint: fadesUp ? .bottom : .top, endPoint: fadesUp ? .top : .bottom))
            .frame(width: width, height: height)
            .offset(y: y)
    }
}

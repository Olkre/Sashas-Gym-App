import SwiftUI

/// One entry represents a matched pair. Keep insertion order for undo.
struct PlateLoad {
    let unit: WeightUnit
    private(set) var bar: Double
    private(set) var pairs: [Double] = []
    /// Earlier states, so Undo also reverses removals and Clear.
    private var history: [[Double]] = []

    var sizes: [Double] {
        unit == .pounds ? [45, 35, 25, 10, 5, 2.5, 1.25] : [25, 20, 15, 10, 5, 2.5, 1.25]
    }
    var bars: [Double] { unit == .pounds ? [45, 35, 25, 15, 0] : [20, 15, 10, 7.5, 5, 0] }
    var side: Double { pairs.reduce(0, +) }
    var total: Double { bar + 2 * side }
    var isCustomBar: Bool { !bars.contains(bar) }
    /// Highest bar weight that keeps the currently loaded plates within the ruler limit.
    var maxCustomBar: Double {
        max(0, floor(max(0, unit.rulerUnit.maximum - 2 * side) * 100) / 100)
    }

    /// A Smith machine's counterbalanced bar starts at 15 lb (7.5 kg).
    init(pounds: Double, unit: WeightUnit, preferredBar: Double? = nil, smith: Bool = false) {
        self.unit = unit
        bar = smith ? (unit == .pounds ? 15 : 7.5) : (unit == .pounds ? 45 : 20)
        if let preferredBar { selectBar(preferredBar) }
        // Round the plate delta once so stored pound conversions and custom bars keep their plates.
        let plateTarget = max(0, ((unit.display(pounds: pounds) - bar) / 2.5).rounded() * 2.5)
        let target = bar + plateTarget
        for size in sizes {
            while total + 2 * size <= target && canAdd(size) {
                pairs.append(size)
            }
        }
    }

    static func normalizeBar(_ weight: Double) -> Double {
        (weight * 100).rounded() / 100
    }

    static func parseBarInput(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return normalizeBar(value)
    }

    static func globalBarKey(unit: WeightUnit, smith: Bool) -> String {
        smith ? "FastGym.plateBar.smith.\(unit.rawValue)" : "FastGym.plateBar.\(unit.rawValue)"
    }

    static func preferredBar(unit: WeightUnit, smith: Bool, exerciseId: String?,
                             defaults: UserDefaults = .standard) -> Double? {
        if let exerciseId, !exerciseId.isEmpty {
            let key = "FastGym.plateBar.exercisePounds.\(exerciseId)"
            if let saved = defaults.object(forKey: key) as? Double {
                return normalizeBar(unit.display(pounds: saved))
            }
        }
        return defaults.object(forKey: globalBarKey(unit: unit, smith: smith)) as? Double
    }

    static func savePreferredBar(_ bar: Double, unit: WeightUnit, smith: Bool, exerciseId: String?,
                                 defaults: UserDefaults = .standard) {
        guard bar.isFinite else { return }
        let normalized = normalizeBar(bar)
        guard normalized >= 0, normalized <= unit.rulerUnit.maximum else { return }
        if let exerciseId, !exerciseId.isEmpty {
            defaults.set(unit.pounds(fromDisplayed: normalized), forKey: "FastGym.plateBar.exercisePounds.\(exerciseId)")
        } else {
            defaults.set(normalized, forKey: globalBarKey(unit: unit, smith: smith))
        }
    }

    func canAdd(_ size: Double) -> Bool {
        sizes.contains(size) && total + 2 * size <= unit.rulerUnit.maximum
    }

    func canSelectBar(_ weight: Double) -> Bool {
        guard weight.isFinite else { return false }
        let normalized = Self.normalizeBar(weight)
        return normalized >= 0 && normalized + 2 * side <= unit.rulerUnit.maximum
    }

    var canUndo: Bool { !history.isEmpty }

    func count(of size: Double) -> Int { pairs.filter { $0 == size }.count }

    mutating func add(_ size: Double) {
        guard canAdd(size) else { return }
        history.append(pairs)
        pairs.append(size)
    }

    /// Takes one pair of `size` off the bar.
    mutating func remove(_ size: Double) {
        guard let index = pairs.lastIndex(of: size) else { return }
        history.append(pairs)
        pairs.remove(at: index)
    }

    mutating func selectBar(_ weight: Double) {
        guard canSelectBar(weight) else { return }
        bar = Self.normalizeBar(weight)
    }

    mutating func undo() {
        if let previous = history.popLast() { pairs = previous }
    }

    mutating func clear() {
        guard !pairs.isEmpty else { return }
        history.append(pairs)
        pairs.removeAll()
    }
}


/// sRGB plate colour with the small amount of maths the shading needs.
private struct PlateTone: Equatable {
    let r: Double
    let g: Double
    let b: Double

    var color: Color { Color(red: r, green: g, blue: b) }
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// Mixes toward white (positive) or black (negative).
    func lit(_ amount: Double) -> Color {
        let target: Double = amount > 0 ? 1 : 0
        let t = abs(amount)
        return Color(red: r + (target - r) * t, green: g + (target - g) * t, blue: b + (target - b) * t)
    }
}

/// How a plate is finished: coloured rubber bumpers, or bare steel change plates.
private enum PlateFinish: Equatable {
    case rubber(PlateTone)
    case steel

    var base: Color {
        switch self {
        case .rubber(let tone): tone.color
        case .steel: Color(red: 0.71, green: 0.725, blue: 0.75)
        }
    }

    /// Identifies the finish in the art cache.
    var key: String {
        switch self {
        case .rubber(let tone): "r\(tone.r),\(tone.g),\(tone.b)"
        case .steel: "s"
        }
    }

    /// Weight lettering: dark on light plates, soft white on dark rubber.
    var ink: Color {
        switch self {
        case .steel: Color(white: 0.2).opacity(0.82)
        case .rubber(let tone): tone.luminance > 0.45 ? Color.black.opacity(0.66) : Color.white.opacity(0.9)
        }
    }
}

/// The sheet's feedback, one generator per feel and re-prepared after each use
/// so the Taptic Engine is already awake for the next tap. iOS applies the
/// system haptics setting; the app has no setting of its own.
@MainActor
private final class PlateHaptics {
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let selection = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()

    func prepare() {
        lightImpact.prepare()
        softImpact.prepare()
        mediumImpact.prepare()
        selection.prepare()
        notification.prepare()
    }

    func added() { lightImpact.impactOccurred(); lightImpact.prepare() }
    func removed() { softImpact.impactOccurred(); softImpact.prepare() }
    func undone() { selection.selectionChanged(); selection.prepare() }
    func cleared() { mediumImpact.impactOccurred(); mediumImpact.prepare() }
    func used() { notification.notificationOccurred(.success); notification.prepare() }
    func blocked() { notification.notificationOccurred(.warning); notification.prepare() }
}

struct PlateEditor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var load: PlateLoad
    @State private var haptics = PlateHaptics()
    @State private var impact = 0
    @State private var barPressed = false
    @State private var impactDirection: CGFloat = 1
    @State private var showingCustomBarPrompt = false
    @State private var customBarText = ""
    /// Set once Use or Cancel answered, so closing the sheet doesn't again.
    @State private var finished = false
    private let initialTotal: Double
    private let initialBar: Double
    private let finish: (Double?) -> Void
    private let exerciseId: String?
    private let smith: Bool

    init(pounds: Double, unit: WeightUnit, smith: Bool = false, exerciseId: String? = nil,
         finish: @escaping (Double?) -> Void) {
        self.finish = finish
        self.exerciseId = exerciseId
        self.smith = smith
        let preferredBar = PlateLoad.preferredBar(unit: unit, smith: smith, exerciseId: exerciseId)
        let load = PlateLoad(pounds: pounds, unit: unit, preferredBar: preferredBar, smith: smith)
        _load = State(initialValue: load)
        initialTotal = load.total
        initialBar = load.bar
    }

    /// Use, or closing the sheet with changed plates/bar: both keep the weight and bar preference.
    private func use() {
        guard !finished else { return }
        finished = true
        PlateLoad.savePreferredBar(load.bar, unit: load.unit, smith: smith, exerciseId: exerciseId)
        finish(load.unit.pounds(fromDisplayed: load.total))
    }

    private var parsedCustomBar: Double? {
        PlateLoad.parseBarInput(customBarText)
    }

    /// Exercise types that load plates on a bar.
    static func supports(_ exerciseType: String?) -> Bool {
        exerciseType == "barbell" || exerciseType == "smith"
    }

    private func weight(_ value: Double) -> String { load.unit.rulerUnit.valueString(value) }

    /// A plate the bar can't take still answers the tap, with a warning.
    private func add(_ size: Double) {
        guard load.canAdd(size) else { haptics.blocked(); return }
        load.add(size)
        haptics.added()
    }

    private func remove(_ size: Double) {
        guard load.count(of: size) > 0 else { return }
        load.remove(size)
        haptics.removed()
    }

    private func rank(_ size: Double) -> Int { load.sizes.firstIndex(of: size) ?? 6 }

    /// Desaturated competition colours; 2.5 and 1.25 are bare steel change plates.
    private func plateFinish(_ size: Double) -> PlateFinish {
        let blue = PlateTone(r: 0.09, g: 0.25, b: 0.55)
        let yellow = PlateTone(r: 0.9, g: 0.67, b: 0.18)
        let green = PlateTone(r: 0.1, g: 0.4, b: 0.27)
        let red = PlateTone(r: 0.68, g: 0.13, b: 0.15)
        let large = load.unit == .pounds ? [blue, yellow, green, red] : [red, blue, yellow, green]
        let index = rank(size)
        if index < 4 { return .rubber(large[index]) }
        return index == 4 ? .rubber(PlateTone(r: 0.2, g: 0.205, b: 0.225)) : .steel
    }

    /// Diameter in the plate grid, relative to a full-size bumper.
    /// Height and thickness on the bar, relative to a 45 lb / 25 kg bumper.
    private func edgeHeight(_ size: Double) -> CGFloat { [1, 1, 1, 0.8, 0.64, 0.5, 0.43][rank(size)] }
    private func edgeThickness(_ size: Double) -> CGFloat { [1, 0.86, 0.72, 0.56, 0.42, 0.26, 0.22][rank(size)] }

    var body: some View {
        VStack(spacing: 8) {
            header.padding(.horizontal, 20)
            ScrollView {
                VStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text(weight(load.total))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: load.total))
                        HStack(spacing: 4) {
                            Text(String(format: AppLanguage.text("%@ per side"), weight(load.side)))
                                .contentTransition(.numericText(value: load.side))
                            Text("·")
                            barMenu {
                                Text(barTitle)
                                    .contentTransition(.numericText(value: load.bar))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.medium)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    // Full sheet width, so plates sliding on and off stay visible to the edge.
                    barbell.frame(height: 124)
                        .padding(.top, 18)
                        .padding(.bottom, 16)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 8) {
                        ForEach(load.sizes, id: \.self) { size in
                            plateButton(size)
                        }
                        undoButton
                    }
                    .padding(.horizontal, 28)
                }
                .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button {
                haptics.used()
                use()
            } label: {
                Text(String(format: AppLanguage.text("Use %@"), weight(load.total)))
                    .font(.headline).monospacedDigit()
                    .contentTransition(.numericText(value: load.total))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
        }
        .padding(.top, 14)
        .ignoresSafeArea(.container, edges: .bottom)
        .tint(Color(uiColor: .fitnessRulerAccent))
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.8), value: load.pairs)
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: load.bar)
        .onChange(of: load.pairs.count) { old, new in
            impactDirection = new > old ? 1 : -1
            impact += 1
        }
        .onAppear { haptics.prepare() }
        // Swiping the sheet away saves changed plates or bar selection, like Use.
        .onDisappear {
            if !finished, load.total != initialTotal || load.bar != initialBar { use() }
        }
        .alert(AppLanguage.text("Custom bar weight"), isPresented: $showingCustomBarPrompt) {
            TextField(weight(load.bar), text: $customBarText)
                .keyboardType(.decimalPad)
            Button(AppLanguage.text("Set")) {
                if let value = parsedCustomBar, load.canSelectBar(value) {
                    load.selectBar(value)
                }
            }
            .disabled(parsedCustomBar.map { !load.canSelectBar($0) } ?? true)
            Button(AppLanguage.text("Cancel"), role: .cancel) {}
        } message: {
            Text(String(format: AppLanguage.text("Enter a weight from 0 to %@."), weight(load.maxCustomBar)))
        }
    }

    private var header: some View {
        HStack {
            Button(AppLanguage.text("Cancel")) { finished = true; finish(nil) }
                .modifier(GlassButtonStyle())
            Spacer()
            Button(AppLanguage.text("Clear")) { load.clear(); haptics.cleared() }
                .modifier(GlassButtonStyle())
                .disabled(load.pairs.isEmpty)
        }
        .fontWeight(.medium)
        .frame(minHeight: 44)
    }

    private var barTitle: String {
        load.bar == 0 ? AppLanguage.text("No bar") : String(format: AppLanguage.text("%@ bar"), weight(load.bar))
    }

    /// Pressing the shaft or bar label picks the bar preset or opens custom entry.
    private func barMenu<LabelView: View>(@ViewBuilder label: () -> LabelView) -> some View {
        Menu {
            ForEach(load.bars, id: \.self) { bar in
                Button {
                    load.selectBar(bar)
                } label: {
                    let title = bar == 0 ? AppLanguage.text("No bar") : weight(bar)
                    if bar == load.bar { Label(title, systemImage: "checkmark") }
                    else { Text(title) }
                }
                .disabled(!load.canSelectBar(bar))
            }
            Divider()
            Button {
                customBarText = ""
                showingCustomBarPrompt = true
            } label: {
                if load.isCustomBar {
                    Label(String(format: AppLanguage.text("Custom (%@)…"), weight(load.bar)), systemImage: "checkmark")
                } else {
                    Label(AppLanguage.text("Custom…"), systemImage: "pencil")
                }
            }
        } label: {
            label()
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(barTitle)
        .accessibilityHint(AppLanguage.text("Choose the bar"))
    }

    private var undoButton: some View {
        VStack(spacing: Self.countGap) {
            Button { load.undo(); haptics.undone() } label: {
                Color.clear.aspectRatio(1.25, contentMode: .fit).overlay {
                    GeometryReader { proxy in
                        let d = min(proxy.size.width, proxy.size.height) * 0.72
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.uturn.backward").font(.system(size: d * 0.26, weight: .semibold))
                            Text(AppLanguage.text("Undo")).font(.system(size: d * 0.17, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.primary)
                        .frame(width: d, height: d)
                        .modifier(GlassCircle())
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    }
                }
            }
            .buttonStyle(PlatePressStyle())
            .disabled(!load.canUndo)
            .accessibilityLabel(AppLanguage.text("Undo"))
            Color.clear.frame(height: PlateCountControl.height)
        }
    }

    /// Room between a plate and its count capsule, which sits in its own row
    /// below the plate so it never covers the plate or a neighbour.
    private static let countGap: CGFloat = 2

    private func plateButton(_ size: Double) -> some View {
        let count = load.count(of: size)
        return VStack(spacing: Self.countGap) {
            plateFace(size)
            ZStack {
                if count > 0 {
                    PlateCountControl(count: count) { remove(size) }
                        .accessibilityLabel(String(format: AppLanguage.text("Remove %@ from each side"), weight(size)))
                        .transition(.scale(scale: 0.3, anchor: .top).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, minHeight: PlateCountControl.height, maxHeight: PlateCountControl.height)
        }
    }

    private func plateFace(_ size: Double) -> some View {
        let count = load.count(of: size)
        return Button { add(size) } label: {
            Color.clear.aspectRatio(1.25, contentMode: .fit).overlay {
                GeometryReader { proxy in
                    // The same plate the bar shows: its camera angle, relative size and thickness.
                    GridPlate(size: size, finish: plateFinish(size), number: FitnessRulerUnit.numberString(size),
                              unit: load.unit.rawValue, height: edgeHeight(size), thickness: edgeThickness(size))
                        .equatable()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .buttonStyle(PlatePressStyle(dimmed: !load.canAdd(size)))
        .contextMenu {
            Button { add(size) } label: {
                Label(String(format: AppLanguage.text("Add %@ to each side"), weight(size)), systemImage: "plus")
            }
            .disabled(!load.canAdd(size))
            Button(role: .destructive) { remove(size) } label: {
                Label(String(format: AppLanguage.text("Remove %@ from each side"), weight(size)), systemImage: "minus")
            }
            .disabled(count == 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(format: AppLanguage.text("Add %@ to each side"), weight(size)))
        .accessibilityValue(String(format: AppLanguage.text("%@ per side"), String(count)))
        .accessibilityAction(named: Text(String(format: AppLanguage.text("Remove %@ from each side"), weight(size)))) {
            remove(size)
        }
    }

    /// Keep insertion order and identity so new plates land on the outside.
    private func placedPlates(start: CGFloat, room: CGFloat, height: CGFloat) -> [PlacedPlate] {
        let pairs = load.pairs
        let gap: CGFloat = 0.6
        let units = pairs.map(edgeThickness).reduce(0, +)
        let unit = min(20, max(0, room - gap * CGFloat(pairs.count)) / max(1, units))
        var seen: [Double: Int] = [:]
        var x = start
        return pairs.map { size in
            let nth = seen[size, default: 0]
            seen[size] = nth + 1
            let width = max(2.5, edgeThickness(size) * unit)
            defer { x += width + gap }
            return PlacedPlate(id: "\(size)#\(nth)", size: size, finish: plateFinish(size),
                               number: FitnessRulerUnit.numberString(size), unit: load.unit.rawValue,
                               x: x, width: width, height: height * edgeHeight(size))
        }
    }

    /// How far the loaded bar bows, in points: nothing empty, a few points near
    /// three plates a side.
    private var barSag: CGFloat {
        // One plate a side leaves the bar straight; it starts to bow from two.
        guard load.pairs.count >= 2 else { return 0 }
        let full: Double = load.unit == .pounds ? 315 : 145
        return 4.5 * CGFloat(pow(min(1, load.side / full), 0.8))
    }

    private var barbell: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let inset: CGFloat = 28
            let sleeve = (size.width - 2 * inset) * 0.31
            let plates = placedPlates(start: 10, room: sleeve - 10 - 26, height: size.height)
            Color.clear.keyframeAnimator(initialValue: PlateImpact(), trigger: impact) { _, motion in
                BarbellRig(sag: barSag, dip: motion.bump * 1.8 * impactDirection, inset: inset, sleeve: sleeve, plates: plates,
                           recoilTime: impactDirection > 0 && !reduceMotion ? motion.elapsed : 0,
                           highlighted: barPressed) { remove($0) }
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        barMenu {
                            Color.clear.contentShape(Rectangle())
                                .frame(width: size.width - 2 * inset - 2 * sleeve - 8)
                        }
                        .buttonStyle(BarPressStyle(pressed: $barPressed))
                    }
            } keyframes: { _ in
                KeyframeTrack(\.elapsed) {
                    // Reset immediately on another tap, even during a previous rebound.
                    MoveKeyframe(0)
                    LinearKeyframe(0, duration: PlateImpact.slideDuration)
                    LinearKeyframe(0.5, duration: 0.5)
                }
                KeyframeTrack(\.bump) {
                    LinearKeyframe(0, duration: PlateImpact.slideDuration)
                    SpringKeyframe(reduceMotion ? 0 : 1, duration: 0.05, spring: .snappy)
                    SpringKeyframe(0, duration: 0.8, spring: Spring(response: 0.36, dampingRatio: 0.34))
                }
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.5, dampingFraction: 0.66), value: load.pairs)
    }
}

private struct PlateImpact {
    static let slideDuration = 0.22
    var bump: CGFloat = 0
    var elapsed: CGFloat = 0
}

private struct PlacedPlate: Identifiable {
    let id: String
    let size: Double
    let finish: PlateFinish
    let number: String
    let unit: String
    /// Distance from the collar along the sleeve.
    let x: CGFloat
    let width: CGFloat
    let height: CGFloat
}

// MARK: - Controls

private struct PlatePressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// Looks unavailable while still taking taps, so a blocked plate can warn.
    var dimmed = false

    init(dimmed: Bool = false) { self.dimmed = dimmed }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .brightness(configuration.isPressed ? -0.025 : 0)
            .opacity(isEnabled && !dimmed ? 1 : 0.38)
            .saturation(isEnabled && !dimmed ? 1 : 0.35)
            .animation(.spring(response: 0.24, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Circle())
    }
}

/// Reports presses on the bar so the shaft can light up under the finger.
private struct BarPressStyle: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in pressed = isPressed }
    }
}

private struct GlassButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        }
    }
}

/// The minus and the count share one glass capsule; only the minus half is a button.
private struct PlateCountControl: View {
    static let height: CGFloat = 28
    let count: Int
    let remove: () -> Void

    var body: some View {
        let content = HStack(spacing: 0) {
            Button(action: remove) {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 30, height: Self.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlatePressStyle())
            Rectangle().fill(.primary.opacity(0.18)).frame(width: 0.5, height: 14)
            Text("×\(count)")
                .font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .padding(.leading, 5).padding(.trailing, 9)
                .frame(minWidth: 26, minHeight: Self.height)
                .allowsHitTesting(false)
        }
        .foregroundStyle(.primary)
        .fixedSize()
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
                .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
        }
    }
}

// MARK: - Plate faces

private enum Steel {
    static func tone(_ value: Double) -> Color { Color(red: value * 0.965, green: value * 0.975, blue: value) }

    /// Brushed, turned steel: a conic sweep of tones reads as machined metal.
    static let brushed = AngularGradient(
        colors: [0.8, 0.95, 0.72, 0.86, 0.6, 0.78, 0.98, 0.74, 0.64, 0.9, 0.8].map(tone),
        center: .center)

    /// Chrome bands across a cylinder, top to bottom.
    static let chrome = Gradient(colors: [0.3, 0.55, 0.88, 0.99, 0.9, 0.72, 0.52, 0.38, 0.32, 0.44, 0.6, 0.4].map(tone))
}

/// Concentric hairlines like the turned face of a calibrated plate.
private struct TurnedRings: View {
    let inner: CGFloat
    let outer: CGFloat
    let light: Double
    let dark: Double

    var body: some View {
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let step = max(0.9, d * 0.008)
            var radius = d * inner
            var index = 0
            while radius < d * outer {
                let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                let color: Color = index.isMultiple(of: 2) ? .black.opacity(dark) : .white.opacity(light)
                context.stroke(ring, with: .color(color), lineWidth: 0.5)
                radius += step
                index += 1
            }
        }
        .allowsHitTesting(false)
    }
}

/// The bowtie reflection a turned surface throws under a single light.
private struct TurnedSheen: View {
    let strength: Double

    var body: some View {
        Circle().fill(AngularGradient(stops: [
            .init(color: .white.opacity(strength * 0.25), location: 0),
            .init(color: .white.opacity(strength * 0.55), location: 0.125),
            .init(color: .clear, location: 0.33),
            .init(color: .clear, location: 0.45),
            .init(color: .white.opacity(strength), location: 0.625),
            .init(color: .clear, location: 0.82),
            .init(color: .white.opacity(strength * 0.25), location: 1)
        ], center: .center))
    }
}

/// Soft shading just inside a circle, for recessed and raised edges.
private struct InnerShade: View {
    let d: CGFloat
    let opacity: Double

    var body: some View {
        Circle()
            .stroke(.black.opacity(opacity), lineWidth: d * 0.05)
            .blur(radius: d * 0.014)
            .offset(y: d * 0.01)
            .clipShape(Circle())
    }
}

private struct SteelHub: View {
    let d: CGFloat
    let fraction: CGFloat

    var body: some View {
        let hub = d * fraction
        let line = max(0.6, d * 0.007)
        ZStack {
            Circle().fill(.black.opacity(0.38)).frame(width: hub + d * 0.02).blur(radius: d * 0.012).offset(y: d * 0.01)
            Circle().fill(Steel.brushed).frame(width: hub)
            TurnedRings(inner: 0.33, outer: 0.48, light: 0.25, dark: 0.07).frame(width: hub, height: hub)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.15), .black.opacity(0.35)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: max(1, d * 0.012))
                .frame(width: hub)
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.75)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: line)
                .frame(width: hub * 0.7)
            Circle().fill(RadialGradient(colors: [Color(white: 0.03), Color(white: 0.17)], center: UnitPoint(x: 0.5, y: 0.66),
                                         startRadius: 0, endRadius: hub * 0.26))
                .frame(width: hub * 0.44)
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .white.opacity(0.8)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: line)
                .frame(width: hub * 0.44)
            Ellipse().fill(.white.opacity(0.6))
                .frame(width: hub * 0.32, height: hub * 0.1)
                .blur(radius: hub * 0.035)
                .rotationEffect(.degrees(-38))
                .offset(x: -hub * 0.21, y: -hub * 0.27)
        }
    }
}

private struct PlateFace: View {
    @Environment(\.colorScheme) private var colorScheme
    let finish: PlateFinish
    let number: String
    let unit: String
    /// On the bar the face is drawn without its own shadows or minimum text size.
    var mounted = false

    var body: some View {
        GeometryReader { proxy in
            let d = min(proxy.size.width, proxy.size.height)
            ZStack {
                // A soft drop shadow plus a tight contact shadow instead of outlines.
                if !mounted {
                    Circle().fill(.black.opacity(0.2)).blur(radius: d * 0.05).scaleEffect(0.94).offset(y: d * 0.055)
                    Circle().fill(.black.opacity(0.28)).blur(radius: d * 0.012).offset(y: d * 0.014)
                }
                switch finish {
                case .rubber(let tone): rubber(tone, d)
                case .steel: steel(d)
                }
                lettering(d)
            }
            .frame(width: d, height: d)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func rubber(_ tone: PlateTone, _ d: CGFloat) -> some View {
        let lip = d * 0.05
        return ZStack {
            // Matte rubber, lit softly from the top left.
            Circle().fill(RadialGradient(colors: [tone.lit(0.1), tone.color, tone.lit(-0.3)],
                                         center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: d * 0.78))
            TurnedRings(inner: 0.19, outer: 0.445, light: 0.03, dark: 0.055)
            TurnedSheen(strength: 0.1)
            // The face sits just below the raised lip.
            InnerShade(d: d, opacity: 0.4).padding(lip)
            // Raised rim lip catching the light.
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.04), .black.opacity(0.28)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: lip)
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.26), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: max(0.6, d * 0.006))
                .padding(lip)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 0.75)
            // Diffuse sheen, never glossy.
            Ellipse().fill(RadialGradient(colors: [.white.opacity(0.12), .clear], center: .center, startRadius: 0, endRadius: d * 0.36))
                .frame(width: d * 0.8, height: d * 0.5)
                .offset(x: -d * 0.12, y: -d * 0.2)
            SteelHub(d: d, fraction: 0.36)
        }
        .clipShape(Circle())
    }

    private func steel(_ d: CGFloat) -> some View {
        let rim = d * 0.04
        return ZStack {
            Circle().fill(Steel.brushed).rotationEffect(.degrees(18))
            Circle().fill(RadialGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.14)],
                                         center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: d * 0.75))
            TurnedRings(inner: 0.15, outer: 0.455, light: 0.2, dark: 0.08)
            TurnedSheen(strength: 0.22)
            InnerShade(d: d, opacity: 0.22).padding(rim)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.1), .black.opacity(0.3)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: rim)
            Circle().strokeBorder(.black.opacity(0.16), lineWidth: 0.6).padding(rim)
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.42)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 0.75)
            // Recessed collar around the bore.
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.4), .white.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: max(1, d * 0.014))
                .frame(width: d * 0.3)
            Circle().fill(RadialGradient(colors: [Color(white: 0.03), Color(white: 0.2)], center: UnitPoint(x: 0.5, y: 0.66),
                                         startRadius: 0, endRadius: d * 0.08))
                .frame(width: d * 0.15)
            Circle().strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .white.opacity(0.85)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: max(0.6, d * 0.007))
                .frame(width: d * 0.15)
        }
        .clipShape(Circle())
        .brightness(colorScheme == .dark ? -0.08 : 0)
    }

    /// Lettering pressed into the plate: a dark upper edge and a lit lower edge.
    private func lettering(_ d: CGFloat) -> some View {
        let steel = finish == .steel
        let edge = max(0.5, d * 0.006)
        let size = max(mounted ? 1 : 11, d * (steel ? 0.175 : 0.17))
        return ZStack {
            Text(number)
                .font(.system(size: size, weight: .heavy, design: .rounded)).monospacedDigit()
                .offset(y: -d * (steel ? 0.29 : 0.305))
            Text(unit.uppercased())
                .font(.system(size: max(mounted ? 1 : 7, d * 0.078), weight: .bold, design: .rounded))
                .tracking(max(mounted ? 0 : 1, d * 0.022))
                .offset(y: d * (steel ? 0.29 : 0.31))
        }
        .foregroundStyle(finish.ink)
        .shadow(color: .black.opacity(steel ? 0.3 : 0.45), radius: 0, y: -edge)
        .shadow(color: .white.opacity(steel ? 0.65 : 0.2), radius: 0, y: edge)
    }
}

// MARK: - Barbell

/// The sleeve's shoulder, a short steel cylinder seen in the same perspective as
/// the plates: its rim, and its right-hand face with the shaft leaving its centre.
private struct SleeveCollar: View {
    static let radius: CGFloat = 16
    let length: CGFloat

    var body: some View {
        let height = Self.radius * 2
        let rx = Self.radius * Perspective.depth
        let rim = Path { path in
            path.addEllipse(in: CGRect(x: 0, y: 0, width: 2 * rx, height: height))
            path.addRect(CGRect(x: rx, y: 0, width: length, height: height))
        }
        return ZStack(alignment: .topLeading) {
            rim.fill(LinearGradient(gradient: Steel.chrome, startPoint: .top, endPoint: .bottom))
            rim.fill(LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .leading, endPoint: .center))
            Ellipse()
                .fill(Steel.brushed)
                .overlay(Ellipse().fill(LinearGradient(colors: [.white.opacity(0.25), .black.opacity(0.2)], startPoint: .top, endPoint: .bottom)))
                .overlay(Ellipse().strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom),
                                                lineWidth: 0.75))
                .frame(width: 2 * rx, height: height)
                .offset(x: length)
        }
        .frame(width: length + 2 * rx, height: height, alignment: .topLeading)
    }
}

/// Chrome shaft (knurled) or sleeve (smooth, capped at its outer end).
private struct BarSteel: View {
    let knurled: Bool
    var capped = false
    var capAtLeading = false

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let outline = Path(roundedRect: rect, cornerRadius: min(2, size.height / 2))
            context.clip(to: outline)
            context.fill(outline, with: .linearGradient(Steel.chrome, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            if knurled {
                var cuts = Path()
                for x in stride(from: CGFloat.zero, to: size.width, by: 1.7) {
                    let distance = abs(x - rect.midX)
                    guard distance > 18, abs(distance - 48) > 2.5 else { continue }
                    let dx = size.height * 0.62
                    cuts.move(to: CGPoint(x: x, y: 0))
                    cuts.addLine(to: CGPoint(x: x + dx, y: size.height))
                    cuts.move(to: CGPoint(x: x, y: size.height))
                    cuts.addLine(to: CGPoint(x: x + dx, y: 0))
                }
                context.stroke(cuts, with: .color(.black.opacity(0.26)), lineWidth: 0.45)
                context.stroke(cuts.offsetBy(dx: 0.55, dy: 0), with: .color(.white.opacity(0.16)), lineWidth: 0.35)
            }
            if capped {
                let cap = CGRect(x: capAtLeading ? 0 : size.width - 2.5, y: 0, width: 2.5, height: size.height)
                let edge = capAtLeading ? [Color.black.opacity(0.3), .white.opacity(0.35)] : [.white.opacity(0.35), .black.opacity(0.3)]
                context.fill(Path(cap), with: .linearGradient(Gradient(colors: edge),
                                                             startPoint: CGPoint(x: cap.minX, y: 0), endPoint: CGPoint(x: cap.maxX, y: 0)))
            }
            context.stroke(outline, with: .color(.black.opacity(0.22)), lineWidth: 0.6)
        }
    }
}

#if DEBUG
extension PlateEditor {
    /// `-FastGymPlateDemo [pounds]` opens the plate calculator after launch with a
    /// local weight, so it can be checked without touching a workout.
    static func runLaunchDemoIfRequested(in window: UIWindow) {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-FastGymPlateDemo") else { return }
        let pounds = args.indices.contains(index + 1) ? Double(args[index + 1]) ?? 185 : 185
        present(pounds: pounds, in: window, attempts: 12)
    }

    /// Retries while launch screens are still animating, which swallow a presentation.
    private static func present(pounds: Double, in window: UIWindow, attempts: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempts == 12 ? 4 : 1)) {
            var top = window.rootViewController
            while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
            guard let top, top.transitionCoordinator == nil, !(top is UIHostingController<PlateEditor>) else {
                if attempts > 0 { present(pounds: pounds, in: window, attempts: attempts - 1) }
                return
            }
            let sheet = UIHostingController(rootView: PlateEditor(pounds: pounds, unit: .current) { _ in
                top.dismiss(animated: true)
            })
            sheet.sheetPresentationController?.detents = [.custom { min(595, $0.maximumDetentValue) }, .large()]
            sheet.sheetPresentationController?.prefersGrabberVisible = true
            top.present(sheet, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if sheet.presentingViewController == nil, attempts > 0 {
                    present(pounds: pounds, in: window, attempts: attempts - 1)
                }
            }
        }
    }
}
#endif

/// Seen a little from the right, so each plate shows its rim and right-hand face.
private enum Perspective {
    /// Width of a face ellipse relative to its height.
    static let depth: CGFloat = 0.3
}

/// The loaded bar: a shaft that bows with the load and two sleeves that follow
/// its ends. `dip` is the short extra bounce when a plate lands or comes off.
private struct BarbellRig: View, Animatable {
    var sag: CGFloat
    var dip: CGFloat
    /// Space left and right of the bar itself, where departing plates stay visible.
    let inset: CGFloat
    let sleeve: CGFloat
    let plates: [PlacedPlate]
    let recoilTime: CGFloat
    let highlighted: Bool
    let remove: (Double) -> Void

    var animatableData: CGFloat {
        get { sag }
        set { sag = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 2 * inset
            let middle = proxy.size.height / 2
            let bend = sag + dip
            let shaft = width - 2 * sleeve
            let angle = atan(4 * bend / max(1, shaft))
            ZStack {
                side(right: false, height: proxy.size.height)
                    .rotationEffect(.radians(-angle), anchor: .trailing)
                    .position(x: inset + sleeve / 2, y: middle + bend)
                // Leaves the left collar's visible face at its centre and runs
                // under the right collar, which hides its end.
                BentShaft(bend: bend, length: shaft)
                    .frame(width: shaft + 4, height: 9 + 24)
                    .brightness(highlighted ? 0.16 : 0)
                    .animation(.easeOut(duration: 0.15), value: highlighted)
                    .position(x: inset + width / 2 + 2, y: middle)
                side(right: true, height: proxy.size.height)
                    .rotationEffect(.radians(angle), anchor: .leading)
                    .position(x: inset + width - sleeve / 2, y: middle + bend)
            }
            .scaleEffect(highlighted ? 0.985 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: highlighted)
            .accessibilityHidden(true)
            // Rotated sleeves swing outside the layout during loading. Give the
            // offscreen layer room for that motion without moving the bar or its controls.
            .frame(width: proxy.size.width, height: proxy.size.height)
            .padding(.vertical, 48)
            .drawingGroup()
            .position(x: proxy.size.width / 2, y: middle)
            .shadow(color: .black.opacity(0.13), radius: 5, y: 6)
            .shadow(color: .black.opacity(0.16), radius: 1.2, y: 1.2)
        }
    }

    /// The incoming plate bounces outward. The existing stack first compresses
    /// toward the collar, then springs back, with less travel deeper in the stack.
    private func recoil(_ plate: PlacedPlate) -> CGFloat {
        guard recoilTime > 0, let incoming = plates.last else { return 0 }
        let distance = incoming.x - plate.x
        let t = recoilTime - min(0.06, distance * 0.0008)
        guard t > 0, t < (distance > 0 ? 0.42 : 0.36) else { return 0 }
        let strength = sqrt(min(1, incoming.size / plate.size))
        let travel = strength * 5.5 / (1 + distance / 45)
        if distance > 0, t < 0.06 {
            return -min(1.4, travel * 0.45) * sin(.pi * t / 0.06)
        }
        let rebound = distance > 0 ? t - 0.06 : t
        return travel * abs(sin(.pi * rebound / 0.18)) * exp(-6.5 * rebound)
    }

    /// One sleeve, drawn back to front: plates further left are further away.
    private func side(right: Bool, height: CGFloat) -> some View {
        let collar: CGFloat = 9
        let collarX = right ? 0 : sleeve - collar
        let ordered = right ? plates : plates.reversed()
        return ZStack(alignment: .leading) {
            CachedSteel(knurled: false, capped: true, capAtLeading: !right).frame(width: sleeve, height: 17)
            if right {
                // Nearer parts are further right: the sleeve leaves the collar's face toward the viewer.
                SleeveCollar(length: collar).offset(x: collarX - SleeveCollar.radius * Perspective.depth)
                CachedSteel(knurled: false)
                    .frame(width: SleeveCollar.radius * Perspective.depth + 1, height: 17)
                    .offset(x: collarX + collar)
            }
            ForEach(ordered) { plate in
                let rx = plate.height / 2 * Perspective.depth
                let along = right ? plate.x : sleeve - plate.x - plate.width
                let travel = (right ? 1 : -1) * (sleeve - plate.x + rx + 8)
                MountedPlate(plate: plate, showsSleeve: true)
                    .frame(width: plate.width + 2 * rx, height: plate.height)
                    .contentShape(Rectangle())
                    .onTapGesture { remove(plate.size) }
                    .offset(x: along - rx + (right ? 1 : -1) * recoil(plate))
                    .transition(.asymmetric(
                        insertion: .modifier(active: SleeveSlide(progress: 1, travel: travel, fades: false),
                                             identity: SleeveSlide(progress: 0, travel: travel, fades: false))
                            .animation(.easeIn(duration: PlateImpact.slideDuration)),
                        // A departing plate passes the plates outside it: in front on the near
                        // (right) sleeve, behind them on the far one.
                        removal: .modifier(active: SleeveSlide(progress: 1, travel: travel, depth: right ? 1000 : -1000),
                                           identity: SleeveSlide(progress: 0, travel: travel))
                            .animation(.easeIn(duration: 0.3))))
            }
            if !right { SleeveCollar(length: collar).offset(x: collarX - SleeveCollar.radius * Perspective.depth) }
            if right {
                Ellipse().fill(Steel.brushed)
                    .overlay(Ellipse().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                    .frame(width: 17 * Perspective.depth, height: 17)
                    .offset(x: sleeve - 8.5 * Perspective.depth)
            }
        }
        .frame(width: sleeve, height: height, alignment: .leading)
    }
}

/// Slides a plate along its sleeve. A plate going on is solid the whole way in;
/// one coming off only fades once it has cleared the end.
private struct SleeveSlide: ViewModifier, Animatable {
    var progress: CGFloat
    let travel: CGFloat
    var fades = true
    var depth: Double = 0

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .offset(x: travel * max(0, progress))
            .opacity(fades ? Double(min(1, max(0, (1 - progress) / 0.2))) : 1)
            .zIndex(depth)
    }
}

/// A sleeve stub whose leading end is the ellipse where it leaves a plate's bore.
private struct SleeveEnd: Shape {
    let depth: CGFloat

    func path(in rect: CGRect) -> Path {
        let rx = rect.height / 2 * depth
        var path = Path(ellipseIn: CGRect(x: rect.minX, y: rect.minY, width: 2 * rx, height: rect.height))
        path.addRect(CGRect(x: rect.minX + rx, y: rect.minY, width: rect.width - rx, height: rect.height))
        return path
    }
}

/// A plate on the bar: its rim as a short cylinder and its right face as an ellipse.
private struct MountedPlate: View {
    let plate: PlacedPlate
    /// On the near sleeve the bar comes out of the bore toward the viewer.
    var showsSleeve = false
    /// Face ellipse width against its height; the grid turns plates nearer face-on.
    var depth: CGFloat = Perspective.depth
    /// Bore diameter in points; just wider than the sleeve.
    var bore: CGFloat = 19
    static let sleeve: CGFloat = 17

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let rx = height / 2 * depth
            let rim = Path { path in
                path.addEllipse(in: CGRect(x: 0, y: 0, width: 2 * rx, height: height))
                path.addRect(CGRect(x: rx, y: 0, width: plate.width, height: height))
            }
            let steel = plate.finish == .steel
            ZStack(alignment: .topLeading) {
                rim.fill(plate.finish.base)
                rim.fill(LinearGradient(stops: [
                    .init(color: .black.opacity(0.5), location: 0),
                    .init(color: .black.opacity(0.04), location: 0.1),
                    .init(color: .white.opacity(steel ? 0.5 : 0.13), location: 0.27),
                    .init(color: .clear, location: 0.5),
                    .init(color: .black.opacity(0.14), location: 0.76),
                    .init(color: .black.opacity(0.55), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                rim.fill(LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .leading,
                                        endPoint: UnitPoint(x: rx / max(1, proxy.size.width) * 2, y: 0.5)))
                CachedPlateFace(finish: plate.finish, number: plate.number, unit: plate.unit)
                    .frame(width: height, height: height)
                    .scaleEffect(x: depth, y: 1)
                    .position(x: rx + plate.width, y: height / 2)
                Ellipse()
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .black.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 0.5)
                    .frame(width: 2 * rx, height: height)
                    .offset(x: plate.width)
                // Every plate has the same bore, so a small plate is mostly hub.
                let cx = rx + plate.width
                let ring = bore * 1.32
                Ellipse()
                    .fill(LinearGradient(gradient: Steel.chrome, startPoint: .top, endPoint: .bottom))
                    .overlay(Ellipse().strokeBorder(.black.opacity(0.3), lineWidth: 0.5))
                    .frame(width: ring * depth, height: ring)
                    .position(x: cx, y: height / 2)
                // The bore: dark inside, its far wall catching a little light.
                Ellipse()
                    .fill(LinearGradient(colors: [.black.opacity(0.95), Color(white: 0.16), Color(white: 0.42)],
                                         startPoint: .leading, endPoint: .trailing))
                    .overlay(Ellipse().strokeBorder(LinearGradient(colors: [.black.opacity(0.6), .white.opacity(0.7)],
                                                                   startPoint: .top, endPoint: .bottom),
                                                    lineWidth: 0.6))
                    .frame(width: bore * depth, height: bore)
                    .position(x: cx, y: height / 2)
                if showsSleeve {
                    // The sleeve comes out of the bore toward the viewer; its end in the
                    // plate's plane is an ellipse, so it never crosses the face.
                    let r = Self.sleeve / 2
                    CachedSteel(knurled: false)
                        .frame(width: r * depth + rx + 1, height: Self.sleeve)
                        .clipShape(SleeveEnd(depth: depth))
                        .position(x: cx + (rx + 1 - r * depth) / 2, y: height / 2)
                }
            }
        }
    }
}

/// The knurled shaft, bowed so its ends drop by `bend`.
private struct BentShaft: View {
    let bend: CGFloat
    let length: CGFloat
    @Environment(\.displayScale) private var scale

    var body: some View {
        // The knurled bar is rasterized once, then drawn in thin vertical strips
        // that follow the bend, so a frame costs a few image blits.
        let size = CGSize(width: length + 4, height: 9)
        let art = ArtCache.image("shaft|\(Int(size.width))", scale: scale) {
            BarSteel(knurled: true).frame(width: size.width, height: size.height)
        }
        return Canvas { context, canvas in
            guard let art else { return }
            let bar = context.resolve(Image(decorative: art, scale: scale))
            let strips = 40
            let step = canvas.width / CGFloat(strips)
            for index in 0..<strips {
                let x = CGFloat(index) * step
                let t = min(1, max(-1, ((x + step / 2) / max(1, length)) * 2 - 1))
                var strip = context
                strip.clip(to: Path(CGRect(x: x, y: 0, width: step + 0.6, height: canvas.height)))
                strip.draw(bar, in: CGRect(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2 + bend * t * t,
                                           width: size.width, height: size.height))
            }
        }
    }
}

// MARK: - Cached art

/// Plate faces and bar steel are drawn with many gradients, rings and blurs, so
/// each is rendered to a bitmap once per size and appearance and reused, and
/// animation frames only move bitmaps around.
@MainActor
private enum ArtCache {
    private static var images: [String: CGImage] = [:]

    static func image<Content: View>(_ key: String, scale: CGFloat, @ViewBuilder content: () -> Content) -> CGImage? {
        let id = "\(key)@\(scale)"
        if let hit = images[id] { return hit }
        let renderer = ImageRenderer(content: content())
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }
        if images.count > 200 { images.removeAll() }
        images[id] = image
        return image
    }
}

/// A plate face from the cache, without its own shadow.
private struct CachedPlateFace: View {
    let finish: PlateFinish
    let number: String
    let unit: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { proxy in
            let d = max(1, min(proxy.size.width, proxy.size.height).rounded())
            let scheme = colorScheme
            if let art = ArtCache.image("face|\(finish.key)|\(number)|\(unit)|\(Int(d))|\(scheme == .dark ? "d" : "l")", scale: scale, content: {
                PlateFace(finish: finish, number: number, unit: unit, mounted: true)
                    .frame(width: d, height: d)
                    .environment(\.colorScheme, scheme)
            }) {
                Image(decorative: art, scale: scale)
                    .resizable()
                    .frame(width: d, height: d)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
    }
}

/// Bar steel from the cache.
private struct CachedSteel: View {
    let knurled: Bool
    var capped = false
    var capAtLeading = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: max(1, proxy.size.width.rounded()), height: max(1, proxy.size.height.rounded()))
            if let art = ArtCache.image("steel|\(knurled)|\(capped)|\(capAtLeading)|\(Int(size.width))x\(Int(size.height))", scale: scale, content: {
                BarSteel(knurled: knurled, capped: capped, capAtLeading: capAtLeading).frame(width: size.width, height: size.height)
            }) {
                Image(decorative: art, scale: scale).resizable()
            }
        }
    }
}

/// A grid plate turned a little, in the bar's perspective, so its thickness shows.
/// A grid button's plate: the bar's plate art, relative sizes and weight-based
/// thickness, turned nearer face-on and scaled so the biggest plate fills the cell.
private struct GridPlate: View, Equatable {
    let size: Double
    let finish: PlateFinish
    let number: String
    let unit: String
    /// Share of a full-size plate's diameter, as on the bar.
    let height: CGFloat
    /// Rim thickness relative to the thickest plate, as on the bar.
    let thickness: CGFloat
    /// Turned about 30° from face-on: the face reads clearly with a hint of rim.
    private static let depth: CGFloat = 0.85
    /// The thickest rim, against a full plate's diameter, as it shows at this angle:
    /// the bar's ratio, foreshortened and slightly exaggerated so weights read apart.
    private static let fullThickness: CGFloat = 20 / 124 * 1.6 * 0.53

    var body: some View {
        GeometryReader { proxy in
            let full = min(proxy.size.height, proxy.size.width / (Self.depth + Self.fullThickness))
            let d = full * height
            let width = max(1.5, full * Self.fullThickness * thickness)
            let rx = d / 2 * Self.depth
            MountedPlate(plate: PlacedPlate(id: "\(size)", size: size, finish: finish, number: number, unit: unit,
                                            x: 0, width: width, height: d), depth: Self.depth, bore: 19 * full / 124)
                .frame(width: 2 * rx + width, height: d)
                .drawingGroup()
                .shadow(color: .black.opacity(0.22), radius: d * 0.04, y: d * 0.04)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

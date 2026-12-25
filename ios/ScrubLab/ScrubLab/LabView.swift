import SwiftUI

private enum Field { case weight, reps }

/// Places the popup between the pill (`progress` 0) and its own spot (1),
/// stretching it from the pill's size so it reads as coming out of it.
private struct Emerge: ViewModifier, Animatable {
    var progress: Double
    var from: CGRect
    var to: CGRect

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress
        let width = from.width + (to.width - from.width) * p
        let height = from.height + (to.height - from.height) * p
        content
            .frame(width: to.width, height: to.height)
            .scaleEffect(x: max(0.01, width / to.width), y: max(0.01, height / to.height))
            .opacity(min(1, p * 3))
            .position(x: from.midX + (to.midX - from.midX) * p,
                      y: from.midY + (to.midY - from.midY) * p)
    }
}

/// Scripted scrub states, so the visuals can be checked without dragging.
///
///     live ──hold(n)──▶ holding lane n ──hold(m)──▶ holding lane m
///       ▲                    │                          │
///       └──── live / touch ──┴──────── cycle ──▶ cycling (lane 0 → last → 0, nudging the value)
enum DemoState: Equatable {
    case live
    case hold(Int)
    case cycle
}

struct LabView: View {
    @State private var settings = LabSettings()
    @State private var weight: Double = ScrubUnit.pounds.start
    @State private var reps: Double = ScrubUnit.reps.start

    // The scrub in progress.
    @State private var active: Field?
    @State private var engine: ScrubEngine?
    @State private var snapshot: ScrubSnapshot?
    @State private var lastX: Double = 0
    @State private var lastMove: TimeInterval = 0
    @State private var lean: Double = 0
    @State private var pop: Double = 1
    @State private var idleTimer: Timer?
    @State private var haptics = ScrubHaptics()

    @State private var frames: [Field: CGRect] = [:]
    @State private var stageWidth: Double = 390
    /// Where the stage starts in the page's space (below the chart in demo mode).
    @State private var stageTop: Double = 0
    /// Where the finger touched down, for the height lanes.
    @State private var touchY: Double = 0

    // Holding at a screen edge.
    @State private var fingerX: Double = 0
    @State private var edgeSince: TimeInterval?
    @State private var edgeCarry: Double = 0
    @State private var edgeStalled = false
    /// −1 repeating at the left edge, 1 at the right, 0 not.
    @State private var edgeDirection: Double = 0

    // The number flying from the pill up into the popup.
    @State private var flight: Double = 1
    @State private var landed = true
    @State private var popupNumbers: [ScrubDesign: CGRect] = [:]
    @State private var pillNumbers: [Field: CGRect] = [:]

    // Quiet nudges: the popup and lanes wait until the drag is a real scrub.
    @State private var revealed = false
    @State private var scrubStart: TimeInterval = 0
    @State private var stepsTaken = 0

    @State private var demo: DemoState = .live
    @State private var demoTimer: Timer?
    @State private var demoTick = 0
    /// Demo mode: hides the controls and shows a chart the scrub drives.
    @AppStorage("ScrubLab.demoMode") private var demoMode = false

    var body: some View {
        VStack(spacing: 0) {
            if demoMode {
                // Chart on top, the set row under it, and the popup
                // opening in the gap between them.
                demoPanel
                stage
                Spacer(minLength: 0)
            } else {
                stage
                controls
            }
        }
        // The stage sits at the top, so its coordinates are the screen's here too.
        .coordinateSpace(.named("stage"))
        .overlay(alignment: .topLeading) {
            // One step size (reps) has no lanes to show.
            if active != nil, revealed, let snapshot, snapshot.bandLabels.count > 1, settings.model.usesDepth, settings.tuning.showLanes {
                HeightLanes(snapshot: snapshot, originY: touchY, width: stageWidth, style: settings.display.laneStyle,
                            display: settings.display)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle(demoMode ? "Bench Press" : "Scrub Lab")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    setDemo(.live)
                    withAnimation(.smooth(duration: 0.3)) {
                        demoMode.toggle()
                        weight = startWeight
                        reps = startReps
                    }
                } label: {
                    // Demo mode shows only a plain settings icon, so it reads like an app.
                    if demoMode {
                        Image(systemName: "slider.horizontal.3")
                    } else {
                        Text("Demo")
                    }
                }
                .accessibilityLabel(demoMode ? "Controls" : "Demo")
            }
        }
        .background(demoMode ? demoPageBackground : pageBackground)
        .tint(scrubAccent)
        .onAppear { weight = startWeight; reps = startReps }
        .onDisappear {
            setDemo(.live)
            end()
        }
        // A held state picks up new tuning or a new model right away.
        .onChange(of: settings.tuning) { restartDemo() }
        .onChange(of: settings.model) { restartDemo() }
    }

    // MARK: Stage

    private var stage: some View {
        ZStack {
            VStack(spacing: 10) {
                if !demoMode { stateBar }
                Spacer()
                setRow
                if !demoMode { readout }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            // Pill frames are measured in the page's space; the popup is placed
            // in the stage's own, which starts lower when the demo chart is above.
            if let active, revealed, let snapshot, settings.design != .pill,
               let frame = frames[active]?.offsetBy(dx: 0, dy: -stageTop) {
                let size = ScrubOverlay.size(for: settings.design, width: stageWidth - 24)
                let x = settings.design == .detailed
                    ? stageWidth / 2
                    : min(max(frame.midX, size.width / 2 + 12), stageWidth - size.width / 2 - 12)
                // In demo mode the stage is just the set row, so the popup
                // rises over the chart's lower edge instead of staying inside.
                let above = frame.minY - 16 - size.height / 2
                let y = demoMode ? above : max(size.height / 2 + 8, above)
                let target = CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
                // Morph out of the pill: start at its size and place, stretch
                // up into the popup, and shrink back into it on release.
                let design = settings.design
                ScrubOverlay(design: design, snapshot: snapshot, pop: pop, width: size.width, display: settings.display,
                             edge: edgeDirection, flight: landed ? 1 : 0) { popupNumbers[design] = $0 }
                    .transition(.modifier(active: Emerge(progress: 0, from: frame, to: target),
                                          identity: Emerge(progress: 1, from: frame, to: target)))
                    .allowsHitTesting(false)
                // The pill's number travelling up into the popup.
                if let local = popupNumbers[design], let source = pillNumbers[active]?.offsetBy(dx: 0, dy: -stageTop) {
                    let bigSize = ScrubOverlay.numberSize(for: design)
                    FlyingNumber(progress: flight, text: snapshot.valueText, unit: snapshot.unit.label,
                                 from: CGPoint(x: source.midX, y: source.midY),
                                 to: CGPoint(x: target.minX + local.midX, y: target.minY + local.midY),
                                 size: bigSize, startScale: 20 / bigSize, flying: !landed)
                        .allowsHitTesting(false)
                }
            }
        }
        // Demo mode keeps the set row right under the chart.
        .frame(height: demoMode ? 96 : 330)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { stageWidth = $0 }
        .onGeometryChange(for: Double.self) { $0.frame(in: .named("stage")).minY } action: { stageTop = $0 }
    }

    /// Fast Gym's collapsed set row: chevron, "8 @ 135 lb" in value pills,
    /// then Copy (inert here) and Remove, which here resets the values.
    private var setRow: some View {
        HStack(spacing: 8) {
            // Demo mode drops the expand chevron; the lab keeps Fast Gym's row.
            if !demoMode {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 40, height: 40)
            }
            HStack(spacing: 4) {
                pill(.reps)
                Text("@").font(Self.textFont).foregroundStyle(.secondary)
                pill(.weight)
                Text(settings.weightUnit.label).font(Self.textFont).foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Image(systemName: "square.fill.on.square").frame(width: 44, height: 44)
                Button(action: resetValues) {
                    Image(systemName: "delete.left.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reset weight and reps")
            }
            .font(.system(size: 16, weight: .medium))
        }
        // The pills sit 15 pt below the card's top, so the start matches.
        .padding(.leading, 15)
        .padding(.trailing, 12)
        .frame(height: 64)
        .background {
            let card = RoundedRectangle(cornerRadius: 24, style: .continuous)
            card.fill(demoMode ? demoCardBackground : setCardBackground)
                // While holding at a screen edge keeps stepping, that side of
                // the card glows, when there's no popup.
                .overlay {
                    // Only when there's no popup to glow instead.
                    EdgeGlow(edge: settings.design == .pill || !revealed ? edgeDirection : 0, width: 56)
                        .clipShape(card)
                }
        }
    }

    static let valueFont = Font.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit()
    static let textFont = Font.system(size: 20, weight: .semibold, design: .rounded)

    private var readout: some View {
        Group {
            if active != nil, revealed, settings.model.usesDepth, settings.tuning.showLanes {
                // The lanes say it all here.
                Text(" ")
            } else if let snapshot, active != nil {
                Text("±\(snapshot.stepText) \(snapshot.unit.label)  ·  \(Int(snapshot.travel)) pt/step  ·  \(Int(snapshot.speed)) pt/s  ·  band \(snapshot.band - snapshot.rowBand)")
            } else {
                Text("Drag a number sideways. Move up or down, or change speed, depending on the model.")
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(height: 32)
    }

    private func pill(_ field: Field) -> some View {
        let unit = field == .weight ? settings.weightUnit : .reps
        let value = field == .weight ? weight : reps
        let isActive = active == field
        let inPlace = isActive && settings.design == .pill
        let display = settings.display
        let popupOpen = isActive && revealed && settings.design != .pill
        // With a popup showing the number, the pill can step back to a dash.
        let dashed = popupOpen && display.dashInPill
        // Same as Fast Gym: accent digits on a 10% accent surface, 16% while held.
        return ZStack {
            if display.steadyWidth {
                Text(unit.widestText(near: value, steps: ScrubEngine(unit: unit, model: settings.model, tuning: settings.tuning, value: value).steps))
                    .font(Self.valueFont).hidden()
            }
            AnimatedNumber(text: dashed ? "–" : unit.format(value), value: value, font: Self.valueFont,
                           color: scrubAccent.opacity(dashed ? 0.6 : 1),
                           style: popupOpen ? .instant : .roll, direction: lean)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { pillNumbers[field] = $0 }
        }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                // Pressed: a deeper fill and a soft glow.
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(scrubAccent.opacity(isActive ? 0.22 : 0.1))
                    .shadow(color: scrubAccent.opacity(isActive ? 0.28 : 0), radius: 8, y: 2)
            }
            .animation(.easeOut(duration: 0.18), value: isActive)
            .frame(height: 44)
            .contentShape(Rectangle())
            .scaleEffect(inPlace ? 1.12 * pop : (isActive ? 1.08 : 1))
        .offset(x: inPlace ? (snapshot?.stretch ?? 0) : 0)
        .overlay(alignment: .bottom) {
            if inPlace, settings.display.stepHints, let snapshot {
                Text("±\(snapshot.stepText)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(scrubAccent)
                    .contentTransition(.numericText())
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: snapshot.step)
                    .offset(y: 26)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.35), value: isActive)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { frames[field] = $0 }
        .gesture(drag(field))
    }

    // MARK: Gesture

    private func drag(_ field: Field) -> some Gesture {
        // Zero distance: the scrub starts on touch-down, so a press alone can
        // open the popup (straight away, or after the quiet-nudge delay).
        DragGesture(minimumDistance: 0, coordinateSpace: .named("stage"))
            .onChanged { gesture in
                let now = CACurrentMediaTime()
                if demo != .live { setDemo(.live) }
                if active == nil {
                    touchY = gesture.startLocation.y
                    begin(field, at: gesture.translation.width)
                }
                guard active == field, var engine else { return }
                fingerX = gesture.location.x
                let dx = gesture.translation.width - lastX
                lastX = gesture.translation.width
                let change = engine.move(dx: dx, depth: gesture.translation.height, time: now)
                self.engine = engine
                lastMove = now
                if abs(dx) > 0.5 { lean = dx > 0 ? 1 : -1 }
                apply(change, engine: engine, field: field, at: now)
            }
            .onEnded { _ in end() }
    }

    private func begin(_ field: Field, at x: Double) {
        let unit = field == .weight ? settings.weightUnit : .reps
        let value = field == .weight ? weight : reps
        let engine = ScrubEngine(unit: unit, model: settings.model, tuning: settings.tuning, value: value)
        self.engine = engine
        snapshot = ScrubSnapshot(engine, lean: 0)
        lastX = x
        lean = 0
        haptics.enabled = settings.tuning.haptics
        haptics.tickGap = settings.tuning.tickGap
        haptics.prepare()
        haptics.begin()
        scrubStart = CACurrentMediaTime()
        stepsTaken = 0
        revealed = !settings.display.quietNudges || demo != .live
        if revealed { launchNumber() }
        withAnimation(.spring(duration: 0.42, bounce: 0.32)) { active = field }
        // Lets speed fall back to zero while the finger rests.
        idleTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { _ in
            MainActor.assumeIsolated { idle() }
        }
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func idle() {
        edgeRepeat(now: CACurrentMediaTime())
        guard let field = active, var engine else { return }
        let now = CACurrentMediaTime()
        revealIfNeeded(engine: engine, at: now)
        guard now - lastMove > 0.06 else { return }
        if now - lastMove > 0.25 { lean = 0 }
        let change = engine.move(dx: 0, depth: engine.depth, time: now)
        self.engine = engine
        apply(change, engine: engine, field: field, at: now)
    }

    /// Holding near a screen edge keeps stepping at the current step size:
    /// left subtracts, right adds. It waits a moment so passing through
    /// doesn't count, then speeds up the closer to the edge and the longer
    /// it's held.
    private func edgeRepeat(now: TimeInterval) {
        guard demo == .live, settings.tuning.edgeRepeat, let field = active, var engine else {
            stopEdgeRepeat()
            return
        }
        let zone = settings.tuning.edgeZone
        let fromLeft = fingerX
        let fromRight = stageWidth - fingerX
        let direction: Double = fromLeft < zone ? -1 : (fromRight < zone ? 1 : 0)
        guard direction != 0 else {
            stopEdgeRepeat()
            return
        }
        let since = edgeSince ?? now
        edgeSince = since
        let held = now - since
        guard held > 0.25 else { return }
        if edgeDirection != direction { edgeDirection = direction }
        // 0 at the inner end of the zone, 1 at the screen edge.
        let closeness = 1 - max(0, min(fromLeft, fromRight)) / zone
        let rate = settings.tuning.edgeRate * (0.5 + closeness) * min(3, 1 + (held - 0.25) / 0.8)
        edgeCarry += rate / 30
        while edgeCarry >= 1 {
            edgeCarry -= 1
            let change = engine.repeatStep(up: direction > 0)
            if change.hitLimit {
                if !edgeStalled { haptics.hitLimit() }
                edgeStalled = true
                edgeCarry = 0
                break
            }
            edgeStalled = false
            lean = direction
            apply(change, engine: engine, field: field, at: now)
        }
        self.engine = engine
    }

    private func stopEdgeRepeat() {
        edgeSince = nil
        edgeCarry = 0
        edgeStalled = false
        if edgeDirection != 0 { edgeDirection = 0 }
    }

    private func apply(_ change: ScrubEngine.Change, engine: ScrubEngine, field: Field, at now: TimeInterval) {
        if change.levelChange != 0 { haptics.levelChanged(bigger: change.levelChange > 0) }
        if let strongest = change.steps.map(\.emphasis).max() {
            haptics.step(strongest, at: now)
            if strongest > .tick { popNow(strongest == .landmark ? 1.16 : 1.07) }
        }
        if change.hitLimit { haptics.hitLimit() }
        if field == .weight { weight = engine.value } else { reps = engine.value }
        snapshot = ScrubSnapshot(engine, lean: lean)
        stepsTaken += change.steps.count
        revealIfNeeded(engine: engine, at: now)
    }

    /// Opens the popup and lanes once the drag is more than a nudge: enough
    /// steps, long enough, or into another height lane.
    private func revealIfNeeded(engine: ScrubEngine, at now: TimeInterval) {
        guard !revealed else { return }
        let display = settings.display
        if Double(stepsTaken) >= display.revealSteps || now - scrubStart >= display.revealDelay || engine.band != engine.rowBand {
            withAnimation(.spring(duration: 0.42, bounce: 0.32)) { revealed = true }
            launchNumber()
        }
    }

    /// Sends the pill's number flying up into the popup as it opens.
    private func launchNumber() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            flight = 0
            landed = false
        }
        // Same spring as the popup itself, so they travel together; hand
        // over to the popup's own number once it has settled.
        withAnimation(.spring(duration: 0.42, bounce: 0.32), completionCriteria: .logicallyComplete) {
            flight = 1
        } completion: {
            landed = true
        }
    }

    private func popNow(_ scale: Double) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { pop = scale }
        DispatchQueue.main.async {
            withAnimation(.spring(duration: 0.4, bounce: 0.45)) { pop = 1 }
        }
    }

    private func end() {
        guard active != nil else { return }
        idleTimer?.invalidate()
        idleTimer = nil
        haptics.end()
        engine = nil
        lean = 0
        stopEdgeRepeat()
        withAnimation(.easeIn(duration: 0.22)) {
            active = nil
            if var snapshot { snapshot.overshoot = 0; self.snapshot = snapshot }
        }
    }

    // MARK: States

    /// Live, one chip per lane, and Cycle.
    private var stateBar: some View {
        let labels = ScrubEngine(unit: settings.weightUnit, model: settings.model, tuning: settings.tuning, value: weight).bandLabels
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                stateChip("Live", selected: demo == .live) { setDemo(.live) }
                if settings.model.usesDepth {
                    ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                        stateChip(label, selected: demo == .hold(index)) { setDemo(.hold(index)) }
                    }
                }
                stateChip(demo == .cycle ? "Cycling" : "Cycle", systemImage: demo == .cycle ? "pause.fill" : "play.fill",
                          selected: demo == .cycle) { setDemo(demo == .cycle ? .live : .cycle) }
                if settings.model.usesDepth, settings.tuning.showLanes {
                    // Tap through the lane styles, even while a state is held.
                    stateChip(settings.display.laneStyle.title, systemImage: "square.stack.3d.down.right", selected: false) {
                        let all = LaneStyle.allCases
                        let next = (all.firstIndex(of: settings.display.laneStyle)! + 1) % all.count
                        settings.display.laneStyle = all[next]
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
        .padding(.top, 8)
    }

    private func stateChip(_ title: String, systemImage: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 10, weight: .bold)) }
                Text(title).monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(selected ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(Capsule().fill(selected ? AnyShapeStyle(scrubAccent) : AnyShapeStyle(setCardBackground)))
        }
        .buttonStyle(.plain)
    }

    private func setDemo(_ state: DemoState) {
        demoTimer?.invalidate()
        demoTimer = nil
        guard state != .live else {
            if demo != .live { demo = .live; end() }
            return
        }
        demo = state
        if active == nil {
            touchY = frames[.weight].map { Double($0.midY) } ?? 0
            begin(.weight, at: 0)
        }
        switch state {
        case .hold(let lane):
            demoMove(toLane: lane, nudge: false)
        case .cycle:
            demoTick = 0
            cycleStep()
            demoTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { _ in
                MainActor.assumeIsolated { cycleStep() }
            }
        case .live:
            break
        }
    }

    private func restartDemo() {
        guard demo != .live else { return }
        let state = demo
        demoTimer?.invalidate()
        demoTimer = nil
        demo = .live
        end()
        setDemo(state)
    }

    /// Up through the lanes and back down, one step of value per beat.
    private func cycleStep() {
        guard let engine else { return }
        let count = settings.model.usesDepth ? engine.bandCount : 1
        let period = max(1, 2 * (count - 1))
        let phase = demoTick % period
        demoTick += 1
        demoMove(toLane: phase < count ? phase : period - phase, nudge: true)
    }

    private func demoMove(toLane lane: Int, nudge: Bool) {
        guard let field = active, var engine else { return }
        let lane = min(max(lane, 0), engine.bandCount - 1)
        let top = engine.bandStart(lane)
        let bottom = lane + 1 < engine.bandCount ? engine.bandStart(lane + 1) : top + 60
        let depth = settings.model.usesDepth ? (lane < engine.rowBand ? top - 30 : (top + bottom) / 2) : 0
        let now = CACurrentMediaTime()
        let change = engine.move(dx: 0, depth: depth, time: now)
        apply(change, engine: engine, field: field, at: now)
        if nudge {
            lean = 1
            let step = engine.move(dx: engine.travelPerStep, depth: depth, time: now + 0.2)
            apply(step, engine: engine, field: field, at: now)
        }
        self.engine = engine
        lastMove = now
    }

    /// Demo mode starts on a heavier set, 255 × 7, which estimates a 315 lb max.
    private var startWeight: Double {
        guard demoMode else { return settings.weightUnit.start }
        return settings.weightUnit == .kilograms ? 115 : 255
    }

    private var startReps: Double { demoMode ? 7 : ScrubUnit.reps.start }

    /// Back to the starting weight and reps, rolling the numbers down (or up).
    private func resetValues() {
        setDemo(.live)
        let start = startWeight
        lean = weight > start ? -1 : 1
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        withAnimation(.snappy(duration: 0.3)) {
            weight = start
            reps = startReps
        }
        // Let the roll finish in the right direction before the lean clears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if active == nil { lean = 0 } }
    }

    // MARK: Demo

    private var demoPanel: some View {
        DemoChart(unit: settings.weightUnit, start: startWeight, weight: weight, reps: reps)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        .transition(.opacity)
    }

    // MARK: Controls

    private var controls: some View {
        @Bindable var settings = settings
        return Form {
            Section("Presets") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ScrubPreset.all) { preset in
                            Button(preset.name) {
                                withAnimation { self.settings.apply(preset) }
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            Section {
                Picker("Design", selection: $settings.design) {
                    ForEach(ScrubDesign.allCases) { Text("\($0.rawValue)").tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 4) {
                    Text(settings.design.title).font(.headline)
                    Text(settings.design.summary).font(.subheadline).foregroundStyle(.secondary)
                }
                if settings.design == .ruler || settings.design == .detailed {
                    Toggle("Legacy ruler", isOn: $settings.display.legacyRuler)
                }
            } header: {
                Text("Design")
            }

            Section {
                Toggle("Show − and + step", isOn: $settings.display.stepHints)
                Toggle("Dash in the pill while dragging", isOn: $settings.display.dashInPill)
                    .disabled(settings.design == .pill)
                Toggle("Steady width", isOn: $settings.display.steadyWidth)
                Toggle("Quiet nudges", isOn: $settings.display.quietNudges)
                if settings.display.quietNudges {
                    slider("Open popup after", value: $settings.display.revealSteps, in: 1...8, step: 1) { "\(Int($0)) steps" }
                    slider("…or after pressing", value: $settings.display.revealDelay, in: 0.05...1, step: 0.05) { String(format: "%.2f s", $0) }
                }
                Picker("Popup number animation", selection: $settings.display.popupTextAnimation) {
                    ForEach(TextAnimation.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(settings.display.popupTextAnimation.summary).font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Display")
            } footer: {
                Text("Quick nudges roll the digits in the pill. Hold to open the popup, then slide up for the finer weight step or down for bigger steps. With quiet nudges off, the popup opens as soon as you press.")
            }

            Section("Sensitivity") {
                ForEach(SensitivityModel.allCases) { model in
                    Button {
                        self.settings.model = model
                    } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.title).foregroundStyle(.primary)
                                Text(model.summary).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if settings.model == model {
                                Image(systemName: "checkmark").foregroundStyle(scrubAccent).fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Tuning") {
                slider("Travel per step", value: $settings.tuning.pointsPerStep, in: 4...48, step: 1) { "\(Int($0)) pt" }
                if settings.model.usesDepth {
                    Toggle("Show height lanes", isOn: $settings.tuning.showLanes)
                    if settings.tuning.showLanes {
                        Picker("Lane style", selection: $settings.display.laneStyle) {
                            ForEach(LaneStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text(settings.display.laneStyle.summary).font(.caption).foregroundStyle(.secondary)
                        if settings.display.laneStyle == .tag {
                            Picker("Tag look", selection: $settings.display.tagLook) {
                                ForEach(TagLook.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            slider("Distance from edge", value: $settings.display.tagInset, in: 4...100, step: 2) { "\(Int($0)) pt" }
                            Toggle("Edge ticks", isOn: $settings.display.tagTicks)
                        }
                    }
                    slider("First lane height", value: $settings.tuning.bandSpacing, in: 20...140, step: 2) { "\(Int($0)) pt" }
                    slider("Lane growth", value: $settings.tuning.bandGrowth, in: 0.5...1.6, step: 0.05) { growth in
                        growth < 0.97 ? String(format: "×%.2f · fine steps roomier", growth)
                            : growth > 1.03 ? String(format: "×%.2f · big steps roomier", growth) : "×1 · even"
                    }
                    slider("Slack going back", value: $settings.tuning.bandSlack, in: 0...30, step: 1) { "\(Int($0)) pt" }
                    Toggle("Mirror height lanes above the row", isOn: $settings.tuning.bothDirections)
                }
                if settings.model == .speed || settings.model == .hybrid {
                    slider("Speed for first bigger step", value: $settings.tuning.speedThreshold, in: 100...1500, step: 25) { "\(Int($0)) pt/s" }
                    slider("Each further step needs", value: $settings.tuning.speedSpread, in: 1.1...3, step: 0.1) { String(format: "×%.1f", $0) }
                    slider("Hold before stepping down", value: $settings.tuning.speedHold, in: 0...1, step: 0.05) { String(format: "%.2f s", $0) }
                }
                if settings.model.usesSpeed {
                    slider("Speed smoothing", value: $settings.tuning.speedSmoothing, in: 0.05...1, step: 0.05) { String(format: "%.2f", $0) }
                }
                if settings.model == .acceleration {
                    slider("Acceleration", value: $settings.tuning.accelerationGain, in: 0...5, step: 0.1) { String(format: "%.1f", $0) }
                }
            }

            Section("Feel") {
                Toggle("Haptics", isOn: $settings.tuning.haptics)
                if settings.tuning.haptics {
                    slider("Shortest gap between ticks", value: $settings.tuning.tickGap, in: 0...0.1, step: 0.005) { "\(Int($0 * 1000)) ms" }
                }
                Toggle("Rubber band at the ends", isOn: $settings.tuning.rubberBand)
                Toggle("Hold at the edge keeps stepping", isOn: $settings.tuning.edgeRepeat)
                if settings.tuning.edgeRepeat {
                    slider("Edge zone", value: $settings.tuning.edgeZone, in: 16...90, step: 2) { "\(Int($0)) pt" }
                    slider("Edge speed", value: $settings.tuning.edgeRate, in: 1...20, step: 0.5) { String(format: "%.1f steps/s", $0) }
                }
            }

            Section {
                Toggle(settings.weightUnit == .pounds ? "Drop the 2.5 lb step" : "Drop the 1 kg step",
                       isOn: $settings.tuning.dropFineStep)
            } header: {
                Text("Steps")
            } footer: {
                Text(settings.tuning.dropFineStep
                     ? (settings.weightUnit == .pounds ? "Weight steps: 5, 10, 25, 45 lb. Reps go one at a time." : "Weight steps: 2.5, 5, 10, 20 kg. Reps go one at a time.")
                     : (settings.weightUnit == .pounds ? "Weight steps: 2.5, 5, 10, 25, 45 lb. Reps go one at a time." : "Weight steps: 1, 2.5, 5, 10, 20 kg. Reps go one at a time."))
            }

            Section("Values") {
                Picker("Weight unit", selection: $settings.weightUnit) {
                    Text("lb").tag(ScrubUnit.pounds)
                    Text("kg").tag(ScrubUnit.kilograms)
                }
                .pickerStyle(.segmented)
                .onChange(of: settings.weightUnit) { weight = startWeight }
                Button("Reset values", action: resetValues)
                Button("Reset tuning", role: .destructive) {
                    self.settings.tuning = ScrubPreset.fastGym.tuning
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

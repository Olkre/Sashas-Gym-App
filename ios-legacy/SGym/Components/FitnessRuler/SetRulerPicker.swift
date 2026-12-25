import SwiftUI

/// A compact set summary that opens the weight and reps editor in place.
struct SetRulerPicker: View {
    @Binding var weight: Double
    @Binding var reps: Int
    var personalRecord: Int? = 100
    /// Completed sets in recency order, newest first.
    var repHistory: [(weight: Double, reps: Int)] = []
    var recentWeights: [Int] = []
    var bestEverWeights: [Int] = []
    var setNumber: Int
    @Binding var isExpanded: Bool
    var onCopy: () -> Void
    var onRemove: () -> Void
    var isSuggested = false
    var onInteractionChanged: (Bool) -> Void = { _ in }

    var onReplayPersonalRecord: (FitnessRulerUnit) -> Void = { _ in }

    var backgroundColor = Color(uiColor: .fitnessRulerBackground)
    var suggestedBeam = SuggestedBeamOptions()
    var suggestedBeamClock: SuggestedBeamClock? = nil
    var labelsAtBottom = false
    var minorLabelsCloser = false
    var tickAlignment = FitnessRulerTickAlignment.bottom

    @Namespace private var valueTransition
    @State private var isHeaderPressed = false
    @State private var isRepsInteracting = false
    @State private var isWeightInteracting = false
    @State private var requestedInput: FitnessRulerUnit?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .trailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
                    withAnimation(Self.expansionAnimation(reduceMotion: reduceMotion)) {
                        isExpanded.toggle()
                    }
                } label: {
                    headerShape.fill(backgroundColor)
                        .frame(minHeight: 64)
                        .overlay {
                            if isSuggested {
                                SuggestedSetBeam(shape: headerShape, options: suggestedBeam, clock: suggestedBeamClock)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(SetHeaderPressButtonStyle(isPressed: $isHeaderPressed))
                .accessibilityLabel("\(isSuggested ? "Suggested set" : "Set"), \(reps) reps at \(WeightRulerPicker.numberString(weight)) pounds")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityHint(isExpanded ? "Collapse the set editor" : "Expand the set editor")

                HStack(spacing: 8) {
                    Image(systemName: isSuggested ? "sparkle" : "chevron.down")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(isSuggested
                            ? AnyShapeStyle(summaryColor)
                            : AnyShapeStyle(Color(uiColor: .label)))
                        .rotationEffect(.degrees(!isSuggested && isExpanded ? 180 : 0))
                        .frame(width: 40, height: 40)
                        .allowsHitTesting(false)
                    Group {
                        if isExpanded {
                            Text("Set \(setNumber)")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .allowsHitTesting(false)
                        } else {
                            HStack(spacing: 4) {
                                summaryInput(String(reps), unit: .reps)
                                // Reserves the separator's slot; the visible "@"
                                // rides on the reps value so it travels with it.
                                Text("@")
                                    .hidden()
                                HStack(spacing: 6) {
                                    summaryInput(WeightRulerPicker.numberString(weight), unit: .pounds)
                                    Text("lb")
                                        .foregroundStyle(.secondary)
                                        .allowsHitTesting(false)
                                }
                                .modifier(SetRulerValueTransition(unit: .pounds, namespace: valueTransition))
                                if let unit = newBestUnit {
                                    RulerNewBestBadge(action: { onReplayPersonalRecord(unit) }, compact: true)
                                        .padding(.leading, 4)
                                }
                            }
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(Color(uiColor: .label))
                    Spacer(minLength: 0)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .padding(.leading, 10)
                .padding(.trailing, 96)

                HStack(spacing: 0) {
                    Button(action: onCopy) {
                        Image(systemName: isSuggested ? "checkmark" : "square.fill.on.square")
                            .frame(width: 40, height: 40)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(isSuggested ? "Accept suggested set" : "Copy set")

                    Button(action: onRemove) {
                        Image(systemName: isSuggested ? "xmark" : "delete.left.fill")
                            .frame(width: 40, height: 40)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(isSuggested ? "Dismiss suggested set" : "Remove set")
                }
                .padding(.trailing, 8)
                .font(.system(size: 16, weight: isSuggested ? .bold : .medium))
                .foregroundStyle(Color(uiColor: .label))
                .buttonStyle(SetActionPressButtonStyle())
            }
            .scaleEffect(isHeaderPressed && !reduceMotion ? 0.98 : 1)
            .opacity(isHeaderPressed ? 0.85 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.9), value: isHeaderPressed)

            if isExpanded {
                VStack(spacing: 4) {
                    RepsRulerPicker(reps: $reps, bottomCornerRadius: 12, previousReps: recentRepsAtSelectedWeight.first, bestEverReps: bestRepsAtSelectedWeight.map { [$0] } ?? [], onInteractionChanged: { active in
                        isRepsInteracting = active
                        onInteractionChanged(active || isWeightInteracting)
                    }, onReplayPersonalRecord: { onReplayPersonalRecord(.reps) }, startsEditing: requestedInput == .reps, backgroundColor: backgroundColor, valueTransition: valueTransition, labelsAtBottom: labelsAtBottom, minorLabelsCloser: minorLabelsCloser, tickAlignment: tickAlignment)
                    WeightRulerPicker(weight: $weight, personalRecord: personalRecord, recentWeights: recentWeights, bestEverWeights: bestEverWeights, topCornerRadius: 12, bottomCornerRadius: 38, onInteractionChanged: { active in
                        isWeightInteracting = active
                        onInteractionChanged(active || isRepsInteracting)
                    }, onReplayPersonalRecord: { onReplayPersonalRecord(.pounds) }, startsEditing: requestedInput == .pounds, backgroundColor: backgroundColor, valueTransition: valueTransition, labelsAtBottom: labelsAtBottom, minorLabelsCloser: minorLabelsCloser, tickAlignment: tickAlignment)
                }
                // Suggested values keep the summary's blue until accepted.
                .environment(\.fitnessRulerAccent, isSuggested ? UIColor(summaryColor) : nil)
                .transition(Self.expansionTransition(reduceMotion: reduceMotion))
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            guard !expanded else { return }
            requestedInput = nil
            isRepsInteracting = false
            isWeightInteracting = false
            onInteractionChanged(false)
        }
        .onDisappear {
            isRepsInteracting = false
            isWeightInteracting = false
            onInteractionChanged(false)
        }
    }

    private func summaryInput(_ value: String, unit: FitnessRulerUnit) -> some View {
        Button {
            requestedInput = unit
            withAnimation(Self.expansionAnimation(reduceMotion: reduceMotion)) {
                isExpanded = true
            }
        } label: {
            Group {
                if unit == .reps {
                    // An overlay leaves the matched frame at the number alone,
                    // so the reps value still lands exactly on its card.
                    summaryValue(value)
                        .overlay(alignment: .trailing) {
                            Text("@")
                                .foregroundStyle(.secondary)
                                .fixedSize()
                                // Sit 4 pt past the value, as in the summary row.
                                .alignmentGuide(.trailing) { $0[.leading] - 4 }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        .modifier(SetRulerValueTransition(unit: .reps, namespace: valueTransition))
                } else {
                    // Weight and its unit share one geometry in the enclosing
                    // HStack, so the label travels at the number's pace.
                    summaryValue(value)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(SetActionPressButtonStyle())
        .accessibilityLabel(unit == .reps ? "Edit reps, \(value)" : "Edit weight, \(value) pounds")
    }

    private var summaryColor: Color {
        isSuggested ? suggestedBeam.valueColor.color : Color(uiColor: .fitnessRulerAccent)
    }

    private func summaryValue(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 20, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(summaryColor)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(summaryColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Exact matches only — drives the "Recent" clock marker on the reps ruler.
    private var recentRepsAtSelectedWeight: [Int] {
        repHistory.filter { abs($0.weight - weight) < 0.001 && $0.reps > 0 }.map(\.reps)
    }

    /// Exact, heavier-floor, and interpolated best — drives the trophy marker.
    private var bestRepsAtSelectedWeight: Int? {
        HistoricalSet.bestReps(at: weight, performances: repHistory)
    }

    private var newBestUnit: FitnessRulerUnit? {
        if let best = bestEverWeights.max() ?? personalRecord, weight > Double(best) {
            return .pounds
        }
        if let best = bestRepsAtSelectedWeight, reps > best {
            return .reps
        }
        return nil
    }

    private var headerShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 24,
            bottomLeadingRadius: isExpanded ? 12 : 24,
            bottomTrailingRadius: isExpanded ? 12 : 24,
            topTrailingRadius: 24,
            style: .continuous
        )
    }

    static func expansionTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .modifier(
            active: SetRulerExpansionReveal(progress: 0),
            identity: SetRulerExpansionReveal(progress: 1)
        )
    }

    static func expansionAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 1)
    }

    /// FastGym's set arrival and removal: a soft spring the rows below and
    /// Add set ride with the new row.
    static let arrivalAnimation = Animation.spring(duration: 0.4, bounce: 0.08)

    /// A new set slides out from under the set above it (or appears under
    /// Add set for the first one), showing its header strip first and
    /// unrolling the rest. Removal is the reverse, fading as it tucks away.
    static func arrivalTransition(fromUnderRowAbove: Bool, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let lift: CGFloat = fromUnderRowAbove ? 72 : 0
        return .asymmetric(
            insertion: .modifier(active: SetRowArrival(progress: 0, lift: lift, fades: false),
                                 identity: SetRowArrival(progress: 1, lift: lift, fades: false)),
            removal: .modifier(active: SetRowArrival(progress: 0, lift: lift, fades: true),
                               identity: SetRowArrival(progress: 1, lift: lift, fades: true))
        )
    }
}

/// Moves a set row between its slot and the strip under the row above,
/// revealing it top-down from the 64 pt header.
private struct SetRowArrival: AnimatableModifier {
    var progress: CGFloat
    var lift: CGFloat
    var fades: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .clipShape(SetRowArrivalClip(progress: progress))
            .offset(y: -lift * (1 - progress))
            // Removal fades in its first half, like FastGym's 0.16 s ease-in.
            .opacity(fades ? min(1, max(0, progress * 2 - 1)) : 1)
    }
}

private struct SetRowArrivalClip: Shape {
    var progress: CGFloat
    private static let overflow: CGFloat = 48
    private static let header: CGFloat = 64

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let overflow = Self.overflow
        let shown = min(rect.height, Self.header) + max(0, rect.height - Self.header) * max(0, progress)
        // Once settled the clip sits past every edge, so glass bloom and
        // press scale that draw outside the row are not cut.
        let bottom = progress >= 1 ? rect.maxY + overflow : rect.minY + shown
        return Path(CGRect(x: rect.minX - overflow, y: rect.minY - overflow,
                           width: rect.width + overflow * 2, height: bottom - rect.minY + overflow))
    }
}

/// Reveal only the height that the surrounding stack has made room for.
/// A full-height fade would draw controls over siblings still moving out of the way.
private struct SetRulerExpansionReveal: AnimatableModifier {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .clipShape(SetRulerExpansionClip(progress: progress))
            .opacity(min(1, max(0, progress)))
    }
}

/// Only the bottom edge reveals. The other edges sit outside the bounds, and
/// once settled the bottom does too: the identity modifier stays applied, and
/// a bounds clip would cut glass bloom and press scale that draw past the row.
private struct SetRulerExpansionClip: Shape {
    var progress: CGFloat
    private static let overflow: CGFloat = 48

    func path(in rect: CGRect) -> Path {
        let progress = min(1, max(0, progress))
        let overflow = Self.overflow
        let bottom = progress >= 1 ? rect.maxY + overflow : rect.minY + rect.height * progress
        return Path(CGRect(x: rect.minX - overflow, y: rect.minY - overflow,
                           width: rect.width + overflow * 2, height: bottom - rect.minY + overflow))
    }
}

private struct SetActionPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Circle()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0))
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.86 : 1)
            .animation(
                reduceMotion ? .easeOut(duration: 0.12) :
                    (configuration.isPressed ? .easeOut(duration: 0.1) : .spring(response: 0.26, dampingFraction: 0.75)),
                value: configuration.isPressed
            )
    }
}

private struct SetHeaderPressButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
            .onDisappear { isPressed = false }
    }
}

/// Match position without stretching digits or changing either endpoint's layout.
/// Each set has its own namespace; standalone rulers have no matching geometry.
struct SetRulerValueTransition: ViewModifier {
    var unit: FitnessRulerUnit
    var namespace: Namespace.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if let namespace, !reduceMotion {
            content.matchedGeometryEffect(id: unit, in: namespace, properties: .position)
        } else {
            content
        }
    }
}

/// The settled value has exceeded the historical best marked on the ruler.
struct RulerNewBestBadge: View {
    var action: () -> Void
    var compact = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if !compact { Text("New best!") }
                Image(systemName: "trophy.fill")
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.indigo)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.indigo.opacity(0.12), in: Capsule())
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(FitnessRulerPressButtonStyle())
        .accessibilityLabel("New best!")
        .accessibilityHint("Replay the personal record notification and confetti")
    }
}

struct SuggestedBeamOptions: Equatable {
    var valueColor = SuggestedValueColor.blue
    var speed = 0.25
    var strength = 0.47
    var glow = 0.44
    var palette = SuggestedBeamPalette.colorful
    var animated = true
}

enum SuggestedValueColor: String, CaseIterable, Identifiable {
    case blue = "Blue", purple = "Purple", teal = "Teal", orange = "Orange"
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .teal: .teal
        case .orange: Color(uiColor: .fitnessRulerAccent)
        }
    }
}

enum SuggestedBeamPalette: String, CaseIterable, Identifiable {
    case colorful = "Colorful", mono = "Mono", ocean = "Ocean", sunset = "Sunset"
    var id: String { rawValue }

    var gradient: LinearGradient {
        let colors: [Color]
        switch self {
        case .colorful:
            colors = [Color(red: 0.16, green: 0.55, blue: 1),
                      Color(red: 0.2, green: 0.78, blue: 0.31),
                      Color(red: 0.39, green: 0.27, blue: 1),
                      Color(red: 0.94, green: 0.2, blue: 0.71),
                      Color(red: 1, green: 0.47, blue: 0.16)]
        case .mono: colors = [.gray, .primary, .gray]
        case .ocean: colors = [.cyan, .blue, .indigo, .purple]
        case .sunset: colors = [.pink, .red, .orange, .yellow]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct SuggestedSetEffectsEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Decorative beam updates can pause while a page scrolls or is offscreen.
    var suggestedSetEffectsEnabled: Bool {
        get { self[SuggestedSetEffectsEnabledKey.self] }
        set { self[SuggestedSetEffectsEnabledKey.self] = newValue }
    }
}

/// Native adaptation of Libraries.dev's colorful border, conic mask and bloom.
/// https://github.com/Jakubantalik/Libraries.dev/blob/main/packages/border-beam/src/styles.ts
struct SuggestedSetBeam<Border: InsettableShape>: View {
    var shape: Border
    var options: SuggestedBeamOptions
    var clock: SuggestedBeamClock? = nil
    var drivesClock = true
    @State private var localClock = SuggestedBeamClock()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.suggestedSetEffectsEnabled) private var effectsEnabled
    @State private var isVisible = false

    private var running: Bool {
        options.animated && effectsEnabled && !reduceMotion && isVisible && scenePhase == .active
    }

    private var animationClock: SuggestedBeamClock { clock ?? localClock }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { context in
            let phase = reduceMotion ? 0 : animationClock.phase(at: context.date)
            let colors = options.palette.gradient
            let strength = options.strength
            let angle = Angle.degrees(phase * 360)
            let mask = AngularGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.3),
                .init(color: .white.opacity(0.1), location: 0.36),
                .init(color: .white.opacity(0.35), location: 0.44),
                .init(color: .white, location: 0.52),
                .init(color: .white, location: 0.8),
                .init(color: .white.opacity(0.35), location: 0.86),
                .init(color: .clear, location: 0.95),
                .init(color: .clear, location: 1)
            ], center: .center, startAngle: angle, endAngle: angle + .degrees(360))
            let highlight = AngularGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.58),
                .init(color: .white.opacity(0.2), location: 0.67),
                .init(color: .white, location: 0.7),
                .init(color: .white.opacity(0.2), location: 0.73),
                .init(color: .clear, location: 0.82),
                .init(color: .clear, location: 1)
            ], center: .center, startAngle: angle, endAngle: angle + .degrees(360))

            ZStack {
                shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                if options.glow > 0 {
                    shape.strokeBorder(colors, lineWidth: 8 * options.glow)
                        .blur(radius: 5 * options.glow)
                        .mask(mask)
                        .opacity(strength * 0.42)
                        .clipShape(shape)
                }
                shape.strokeBorder(colors, lineWidth: 1.5)
                    .mask(mask)
                    .opacity(strength)
                shape.strokeBorder(colorScheme == .dark ? Color.white : Color.black, lineWidth: 1)
                    .mask(highlight)
                    .blur(radius: 0.5)
                    .opacity(strength * 0.75)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: running, initial: true) { _, active in
            if drivesClock { animationClock.configure(running: active, speed: options.speed) }
        }
        .onChange(of: options.speed, initial: true) { _, speed in
            if drivesClock { animationClock.configure(running: running, speed: speed) }
        }
    }
}

/// One clock lets a nearby surface reflect the beam without drifting out of phase.
final class SuggestedBeamClock {
    private var started = Date()
    private var phaseAtStart = 0.0
    private var speed = 1.0
    private var running = false

    func phase(at date: Date) -> Double {
        let elapsed = running ? max(0, date.timeIntervalSince(started)) : 0
        return (phaseAtStart + elapsed * speed / 1.96).truncatingRemainder(dividingBy: 1)
    }

    func configure(running: Bool, speed: Double) {
        guard self.running != running || self.speed != speed else { return }
        let now = Date()
        phaseAtStart = phase(at: now)
        started = now
        self.running = running
        self.speed = speed
    }
}

/// Shared by the session editor and Labs so glass, reflection and layout stay in sync.
struct RulerAddSetButton: View {
    var reflectsInlineValues = false
    var reflectsSuggestion = false
    var beamOptions = SuggestedBeamOptions()
    var beamClock: SuggestedBeamClock? = nil
    var action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var reflectionOptions: SuggestedBeamOptions {
        var options = beamOptions
        options.strength = min(1, options.strength * 1.5)
        options.glow *= 1.5
        return options
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                    Text("Add set")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                    Spacer()
                }
                .foregroundStyle(.primary)
                .padding(.leading, 10)
                .padding(.trailing, 8)
                .frame(minHeight: 64)
                .glassEffect(.regular.tint(colorScheme == .dark ? .black.opacity(0.7) : AppTheme.exerciseBackground).interactive(), in: .rect(cornerRadius: 24))
                .overlay {
                    if reflectsInlineValues {
                        ZStack {
                            RadialGradient(colors: [.orange.opacity(0.06), .clear],
                                           center: UnitPoint(x: 0.25, y: -0.08),
                                           startRadius: 0, endRadius: 48)
                            RadialGradient(colors: [.orange.opacity(0.06), .clear],
                                           center: UnitPoint(x: 0.45, y: -0.08),
                                           startRadius: 0, endRadius: 54)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .overlay {
                    if reflectsSuggestion {
                        SuggestedSetBeam(
                            shape: RoundedRectangle(cornerRadius: 24, style: .continuous),
                            options: reflectionOptions, clock: beamClock, drivesClock: false
                        )
                        .scaleEffect(x: 1, y: -1)
                        .blur(radius: 3)
                        .opacity(colorScheme == .dark ? 1 : 0.6)
                        .mask(LinearGradient(stops: [
                            .init(color: .white, location: 0),
                            .init(color: .white.opacity(0.65), location: 0.3),
                            .init(color: .clear, location: 0.8)
                        ], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 24))
                // Reserve room for the interactive glass and its edge bloom inside
                // the effect container; compensate outside to keep the row size.
                .padding(24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add set")
        }
        .padding(-24)
        .zIndex(0)
    }
}

struct RulerHistoryLegend: View {
    var body: some View {
        HStack(spacing: 10) {
            Label("Recent", systemImage: "clock.arrow.circlepath")
            Text("•").opacity(0.5).accessibilityHidden(true)
            Label("Best ever", systemImage: "trophy.fill")
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
    }
}

import SwiftUI
import UIKit
import Symbols
import AudioToolbox

/// A compact numeric editor with the same metrics as the resting value label.
struct FitnessRulerNumberField: UIViewRepresentable {
    @Binding var text: String
    var focus: Binding<Bool>
    var unit: FitnessRulerUnit

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = RulerTextField()
        let font = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        field.font = font.fontDescriptor.withDesign(.rounded).map {
            UIFont(descriptor: $0, size: 20)
        } ?? font
        field.textColor = .fitnessRulerAccent
        field.tintColor = .fitnessRulerAccent
        field.keyboardType = unit == .pounds ? .decimalPad : .numberPad
        field.borderStyle = .none
        field.contentVerticalAlignment = .center
        field.adjustsFontSizeToFitWidth = false
        field.clipsToBounds = false
        field.delegate = context.coordinator
        context.coordinator.configureAccessory(field)
        field.onMoveToWindow = { [weak field, weak coordinator = context.coordinator] in
            guard let field else { return }
            coordinator?.requestFocus(field)
        }
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.accessibilityLabel = unit == .pounds ? "Weight in pounds" : "Repetitions"
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let accent = context.environment.fitnessRulerAccent ?? .fitnessRulerAccent
        field.textColor = accent
        field.tintColor = accent
        if field.text != text { field.text = text }
        context.coordinator.configureAccessory(field)
        context.coordinator.requestFocus(field)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: FitnessRulerNumberField
        init(_ parent: FitnessRulerNumberField) { self.parent = parent }
        @objc func done() { parent.focus.wrappedValue = false }

        func configureAccessory(_ field: UITextField) {
            let host = (field.inputAccessoryView as? KeyboardAccessoryHostView) ?? KeyboardAccessoryHostView()
            let weight = Binding<String>(
                get: { [weak self] in self?.parent.unit == .pounds ? self?.parent.text ?? "" : "" },
                set: { [weak self] value in
                    guard let self, self.parent.unit == .pounds else { return }
                    self.parent.text = value
                }
            )
            let reps = Binding<String>(
                get: { [weak self] in self?.parent.unit == .reps ? self?.parent.text ?? "" : "" },
                set: { [weak self] value in
                    guard let self, self.parent.unit == .reps else { return }
                    self.parent.text = value
                }
            )
            host.configure(rootView: KeyboardAccessory(
                focusedKind: parent.unit == .pounds ? .weight : .reps,
                prRepsSuggestion: nil,
                recentWeightSuggestion: nil,
                dismiss: { [weak self] in self?.done() },
                onValueApplied: { [weak self, weak field] in
                    guard let self, let field else { return }
                    field.text = self.parent.text
                    field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
                },
                weight: weight,
                reps: reps
            ))
            host.frame = CGRect(x: 0, y: 0, width: field.window?.bounds.width ?? field.bounds.width,
                                height: KeyboardAccessoryHostView.height)
            if field.inputAccessoryView !== host {
                field.inputAccessoryView = host
                if field.isFirstResponder { field.reloadInputViews() }
            }
        }

        func requestFocus(_ field: UITextField) {
            // Focus does not write SwiftUI state; the end-editing callback below
            // defers its binding update. Start UIKit's keyboard presentation as
            // soon as the field is attached instead of queuing another view pass.
            if parent.focus.wrappedValue {
                guard let window = field.window, !field.isFirstResponder else { return }
                field.inputAccessoryView?.frame.size.width = window.bounds.width
                if field.becomeFirstResponder() {
                    field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
                }
            } else if field.isFirstResponder {
                field.resignFirstResponder()
            }
        }
        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }
        func textFieldDidEndEditing(_ textField: UITextField) {
            DispatchQueue.main.async { [weak self, weak textField] in
                guard let self, let textField, !textField.isFirstResponder,
                      self.parent.focus.wrappedValue else { return }
                self.parent.focus.wrappedValue = false
            }
        }
    }
}

private final class RulerTextField: UITextField {
    var onMoveToWindow: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        onMoveToWindow?()
    }
    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.insetBy(dx: 10, dy: 0) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.insetBy(dx: 10, dy: 0) }
}

struct FitnessRulerPressButtonStyle: ButtonStyle {
    @State private var releaseScale: CGFloat = 1

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : releaseScale)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { wasPressed, isPressed in
                guard wasPressed && !isPressed else { return }
                withAnimation(.spring(response: 0.2, dampingFraction: 0.62)) {
                    releaseScale = 1.045
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.48)) {
                        releaseScale = 1
                    }
                }
            }
    }
}

/// Shared mechanics for the weight and reps pickers; reps always use whole steps.
enum FitnessRulerUnit {
    case pounds
    case reps

    var maximum: Double { self == .pounds ? 600 : 50 }
    var defaultSpacing: CGFloat { self == .reps ? 15 : 10 }

    func step(expanded: Bool) -> Double {
        self == .pounds && expanded ? 0.5 : 1
    }

    func valueString(_ value: Double) -> String {
        "\(Self.numberString(value)) \(self == .pounds ? "lb" : "reps")"
    }

    static func numberString(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
}

enum FitnessRulerTickAlignment: String, CaseIterable, Identifiable {
    case top = "Top", center = "Center", bottom = "Bottom"
    var id: String { rawValue }

    func top(for height: CGFloat) -> CGFloat {
        let railBottom: CGFloat = 57
        let longestHeight: CGFloat = (57 - 28) * 0.75
        switch self {
        case .top: return railBottom - longestHeight
        case .center: return railBottom - longestHeight / 2 - height / 2
        case .bottom: return railBottom - height
        }
    }
}

struct FitnessValueRuler: UIViewRepresentable {
    @Binding var value: Double
    var unit: FitnessRulerUnit
    var personalRecord: Int? = nil
    var previousValue: Int? = nil
    var recentValues: [Int] = []
    var bestEverValues: [Int] = []
    var onInteractionChanged: (Bool) -> Void = { _ in }
    var labelsAtBottom = false
    var minorLabelsCloser = false
    var tickAlignment = FitnessRulerTickAlignment.bottom

    func makeUIView(context: Context) -> FitnessValueRulerView {
        let view = FitnessValueRulerView(unit: unit)
        view.personalRecord = personalRecord
        view.previousValue = previousValue
        view.recentValues = recentValues
        view.bestEverValues = bestEverValues
        view.labelsAtBottom = labelsAtBottom
        view.minorLabelsCloser = minorLabelsCloser
        view.tickAlignment = tickAlignment
        view.customAccent = context.environment.fitnessRulerAccent
        view.setValue(value)
        view.onChange = { value = $0 }
        view.onInteractionChanged = onInteractionChanged
        return view
    }

    func updateUIView(_ view: FitnessValueRulerView, context: Context) {
        view.customAccent = context.environment.fitnessRulerAccent
        view.onChange = { value = $0 }
        view.onInteractionChanged = onInteractionChanged
        view.personalRecord = personalRecord
        view.previousValue = previousValue
        view.recentValues = recentValues
        view.bestEverValues = bestEverValues
        view.labelsAtBottom = labelsAtBottom
        view.minorLabelsCloser = minorLabelsCloser
        view.tickAlignment = tickAlignment
        view.setValue(value)
    }
}

/// UIScrollView supplies momentum, rubber-banding and interruption. Drawing is
/// confined to visible ticks; SwiftUI only receives changes to the selected step.
final class FitnessValueRulerView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var onChange: ((Double) -> Void)?
    var onInteractionChanged: ((Bool) -> Void)?
    private var publishesInteraction = false

    var tickAlignment: FitnessRulerTickAlignment {
        get { ink.tickAlignment }
        set {
            guard ink.tickAlignment != newValue else { return }
            ink.tickAlignment = newValue
            ink.setNeedsDisplay()
        }
    }

    var minorLabelsCloser: Bool {
        get { ink.minorLabelsCloser }
        set {
            guard ink.minorLabelsCloser != newValue else { return }
            ink.minorLabelsCloser = newValue
            ink.setNeedsDisplay()
        }
    }

    var labelsAtBottom: Bool {
        get { ink.labelsAtBottom }
        set {
            guard ink.labelsAtBottom != newValue else { return }
            ink.labelsAtBottom = newValue
            ink.setNeedsDisplay()
        }
    }

    var customAccent: UIColor? {
        get { ink.customAccent }
        set {
            guard ink.customAccent != newValue else { return }
            ink.customAccent = newValue
            ink.setNeedsDisplay()
        }
    }

    private func publishInteraction(_ active: Bool) {
        guard publishesInteraction != active else { return }
        publishesInteraction = active
        onInteractionChanged?(active)
    }
    var personalRecord: Int? {
        get { ink.personalRecord }
        set {
            guard ink.personalRecord != newValue else { return }
            ink.personalRecord = newValue
            ink.setNeedsDisplay()
        }
    }
    private let scrollView = UIScrollView()
    var previousValue: Int? {
        get { ink.previousValue }
        set {
            guard ink.previousValue != newValue else { return }
            ink.previousValue = newValue
            ink.setNeedsDisplay()
        }
    }
    var recentValues: [Int] = [] {
        didSet { ink.recentValues = recentValues; ink.setNeedsDisplay() }
    }
    var bestEverValues: [Int] = [] {
        didSet { ink.bestEverValues = bestEverValues; ink.setNeedsDisplay() }
    }
    private let ink = FitnessRulerInkView()
    private let feedback = UISelectionFeedbackGenerator()
    private let softFeedback = UIImpactFeedbackGenerator(style: .soft)
    private var lastHapticTime: CFTimeInterval = 0
    private var needsSettlementFeedback = false
    private var isDraggingRuler = false
    private var lastInteractionEnd: CFTimeInterval = -.infinity
    var isInteracting: Bool {
        isDraggingRuler || scrollView.isTracking || scrollView.isDecelerating || precision
            || CACurrentMediaTime() - lastInteractionEnd < 0.35
    }
    private var selectedValue: Double = 100
    private var pointsPerUnit: CGFloat = 10
    private var precision = false
    private var changingScale = false
    private var centeringTappedValue = false
    private var lastAnimatedValue: Double = 0
    private var displayLink: CADisplayLink?
    private var scaleStart: CFTimeInterval = 0
    private var scaleFrom: CGFloat = 10
    private var scaleTo: CGFloat = 10
    private var scaleAnchor: CGFloat = 100
    private var precisionPanTranslation: CGFloat?
    private var correctingPrecisionOffset = false
    private var stationaryHoldTask: DispatchWorkItem?
    private var lastWidth: CGFloat = 0
    private var minimum: Double { unit == .reps ? 1 : 0 }
    private let unit: FitnessRulerUnit
    private var maximum: Double { unit.maximum }

    init(unit: FitnessRulerUnit) {
        self.unit = unit
        super.init(frame: .zero)
        selectedValue = unit == .pounds ? 100 : 10
        // Reps start in the five-mark ruler layout with wider spacing.
        pointsPerUnit = unit.defaultSpacing
        scaleFrom = pointsPerUnit
        scaleTo = pointsPerUnit
        scaleAnchor = CGFloat(selectedValue)
        ink.unit = unit
        ink.selectedValue = selectedValue
        ink.onMarkerTransitionStarted = { [weak self] in self?.startDisplayLink() }
        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .normal
        scrollView.alwaysBounceHorizontal = true
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(panChanged(_:)))
        addSubview(scrollView)
        ink.isUserInteractionEnabled = false
        addSubview(ink)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdChanged(_:)))
        hold.minimumPressDuration = 0.3
        hold.allowableMovement = 12
        hold.cancelsTouchesInView = false
        hold.delegate = self
        scrollView.addGestureRecognizer(hold)
        let tap = UITapGestureRecognizer(target: self, action: #selector(rulerTapped(_:)))
        tap.require(toFail: hold)
        tap.require(toFail: scrollView.panGestureRecognizer)
        scrollView.addGestureRecognizer(tap)
        isAccessibilityElement = true
        accessibilityLabel = unit == .pounds ? "Weight in pounds" : "Repetitions"
        accessibilityHint = "Tap a tick or swipe to adjust. Hold before dragging for finer control."
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Resizing the scroll view can emit a delegate callback before its
        // content offset is restored. Preserve the bound value during layout.
        let wasChangingScale = changingScale
        changingScale = true
        scrollView.frame = bounds
        ink.frame = bounds
        if bounds.width != lastWidth {
            lastWidth = bounds.width
            let wasCentering = centeringTappedValue
            centeringTappedValue = true
            configureContent()
            scrollView.contentOffset.x = offset(for: CGFloat(selectedValue))
            centeringTappedValue = wasCentering
        }
        changingScale = wasChangingScale
        refreshInk()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stationaryHoldTask?.cancel()
            stationaryHoldTask = nil
            // SwiftUI flushes the row draft on disappearance. Reset this latch
            // without publishing state from UIKit during view teardown.
            publishesInteraction = false
            isDraggingRuler = false
            displayLink?.invalidate()
            displayLink = nil
            needsSettlementFeedback = false
        }
    }

    func setValue(_ value: Double) {
        let value = min(maximum, max(minimum, value))
        guard value != selectedValue else { return }
        ink.liftsLabelImmediately = true
        let previousValue = selectedValue
        if window != nil {
            playSoftFeedback(intensity: 0.55)
            needsSettlementFeedback = true
            ink.selectionPulseStarted = CACurrentMediaTime()
            startDisplayLink()
        }
        changingScale = false
        // Programmatic input can contain fractions between the visible ticks.
        // Suppress scroll quantization while moving to that exact weight.
        centeringTappedValue = true
        lastAnimatedValue = Double(liveValue)
        selectedValue = value
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        let target = CGPoint(x: offset(for: CGFloat(value)), y: 0)
        let animate = window != nil && !UIAccessibility.isReduceMotionEnabled && abs(scrollView.contentOffset.x - target.x) > 0.5
        scrollView.setContentOffset(target, animated: animate)
        if !animate {
            centeringTappedValue = false
            if window != nil { highlightCrossedTicks(from: previousValue, to: value) }
            needsSettlementFeedback = false
        }
        refreshInk()
    }

    private func configureContent() {
        scrollView.contentSize = CGSize(width: bounds.width + CGFloat(maximum - minimum) * pointsPerUnit, height: bounds.height)
    }

    private func offset(for value: CGFloat) -> CGFloat {
        (value - CGFloat(minimum)) * pointsPerUnit
    }

    private var liveValue: CGFloat {
        CGFloat(minimum) + scrollView.contentOffset.x / pointsPerUnit
    }

    private func refreshInk() {
        ink.value = liveValue
        ink.pointsPerUnit = pointsPerUnit
        ink.selectedValue = centeringTappedValue || scrollView.isTracking || scrollView.isDecelerating
            ? Double(liveValue) : selectedValue
        ink.selectionIsSettled = !isDraggingRuler && !scrollView.isTracking
            && !scrollView.isDecelerating && !centeringTappedValue && !precision && !changingScale
        if ink.isAnimatingLabelSettlement { startDisplayLink() }
        ink.setNeedsDisplay()
        accessibilityValue = unit.valueString(selectedValue)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        ink.liftsLabelImmediately = false
        publishInteraction(true)
        isDraggingRuler = true
        centeringTappedValue = false
        lastAnimatedValue = Double(liveValue)
        if precision || changingScale {
            scaleAnchor = liveValue
            precisionPanTranslation = scrollView.panGestureRecognizer.translation(in: scrollView).x
        }
        needsSettlementFeedback = false
        feedback.prepare()
        softFeedback.prepare()
        refreshInk()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !correctingPrecisionOffset else { return }
        if (precision || changingScale), scrollView.isTracking, precisionPanTranslation != nil {
            // UIKit's pan still uses the offset from before zooming. Consume
            // finger displacement instead, in the ruler's current scale.
            updatePrecisionAnchorFromPan()
            correctingPrecisionOffset = true
            scrollView.contentOffset.x = offset(for: scaleAnchor)
            correctingPrecisionOffset = false
        }
        guard !changingScale else { refreshInk(); return }
        if centeringTappedValue {
            let currentValue = Double(liveValue)
            highlightCrossedTicks(from: lastAnimatedValue, to: currentValue)
            lastAnimatedValue = currentValue
            refreshInk()
            return
        }
        // Layout and programmatic offset callbacks must never publish into SwiftUI.
        guard scrollView.isTracking || scrollView.isDecelerating else { refreshInk(); return }
        let step: Double = unit.step(expanded: precision)
        let value = min(maximum, max(minimum, (Double(liveValue) / step).rounded() * step))
        if scrollView.isTracking || scrollView.isDecelerating {
            let currentValue = Double(liveValue)
            highlightCrossedTicks(from: lastAnimatedValue, to: currentValue)
            lastAnimatedValue = currentValue
        }
        if value != selectedValue {
            selectedValue = value
            ink.selectionPulseStarted = CACurrentMediaTime()
            startDisplayLink()
            onChange?(value)
        }
        refreshInk()
    }

    private func highlightCrossedTicks(from oldValue: Double, to newValue: Double) {
        let expanded = pointsPerUnit > 25
        let step = unit == .reps && expanded ? 0.25 : unit.step(expanded: expanded)
        let first = max(0, Int(ceil(min(oldValue, newValue) / step)))
        let last = min(Int(maximum / step), Int(floor(max(oldValue, newValue) / step)))
        let now = CACurrentMediaTime()
        var crossedTick = false
        if first <= last {
            // Use the ruler's tick grid even when input starts at a fractional value.
            for index in first...last {
                let tick = Double(index) * step
                if tick != oldValue {
                    ink.flashes[tick] = now
                    crossedTick = true
                }
            }
        }
        guard crossedTick else { return }
        needsSettlementFeedback = window != nil
        let selectionStep = unit.step(expanded: expanded)
        // Limit fast flicks to a light rhythm instead of a continuous buzz.
        // Visual highlights still track every crossed tick on every frame.
        if window != nil, now - lastHapticTime >= 0.045,
           floor(oldValue / selectionStep) != floor(newValue / selectionStep) {
            feedback.selectionChanged()
            feedback.prepare()
            // A quiet system click gives the ruler a tactile-sounding cue without
            // starting an audio session or interrupting music and other playback.
            AudioServicesPlaySystemSound(1104)
            lastHapticTime = now
        }
        startDisplayLink()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let step = CGFloat(unit.step(expanded: precision))
        // A precise hold ends at the finger's value, rather than a momentum
        // target calculated using the pre-zoom pan's coordinate system.
        let projected = precisionPanTranslation != nil ? liveValue
            : CGFloat(minimum) + targetContentOffset.pointee.x / pointsPerUnit
        let snapped = min(CGFloat(maximum), max(CGFloat(minimum), (projected / step).rounded() * step))
        targetContentOffset.pointee.x = offset(for: snapped)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishInteraction() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { finishInteraction() }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        publishInteraction(false)
        centeringTappedValue = false
        playSettlementFeedback()
        refreshInk()
    }

    @objc private func rulerTapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, !changingScale else { return }
        ink.liftsLabelImmediately = true
        publishInteraction(true)
        let tapPoint = gesture.location(in: self)
        let x = tapPoint.x
        let step = CGFloat(unit.step(expanded: precision))
        let tappedValue = liveValue + (x - bounds.midX) / pointsPerUnit
        let roundedValue = Double((tappedValue / step).rounded() * step)
        let nearestFive = (roundedValue / 5).rounded() * 5
        // History labels and their leading symbols select their exact tick.
        // Only unmarked weight ticks prefer a nearby major tick. Reps select
        // the tapped integer, including the ticks beside multiples of five.
        let markedValues = recentValues + bestEverValues
            + [previousValue, personalRecord].compactMap { $0 }
        let tapSelection = ink.markedValue(at: tapPoint)
            ?? (markedValues.contains(Int(roundedValue)) && roundedValue == roundedValue.rounded()
                ? roundedValue
                : (unit == .pounds && abs(roundedValue - nearestFive) <= 1 ? nearestFive : roundedValue))
        let value = min(maximum, max(minimum, tapSelection))
        lastAnimatedValue = Double(liveValue)
        selectedValue = value
        ink.flashes[value] = CACurrentMediaTime()
        ink.selectionPulseStarted = CACurrentMediaTime()
        playSoftFeedback(intensity: 0.55)
        needsSettlementFeedback = value != Double(liveValue)
        onChange?(value)
        startDisplayLink()
        let target = CGPoint(x: offset(for: CGFloat(value)), y: 0)
        centeringTappedValue = !UIAccessibility.isReduceMotionEnabled
            && abs(scrollView.contentOffset.x - target.x) > 0.5
        scrollView.setContentOffset(target, animated: centeringTappedValue)
        if !centeringTappedValue {
            needsSettlementFeedback = false
            publishInteraction(false)
        }
        refreshInk()
    }

    private func finishInteraction() {
        stationaryHoldTask?.cancel()
        stationaryHoldTask = nil
        isDraggingRuler = false
        precisionPanTranslation = nil
        lastInteractionEnd = CACurrentMediaTime()
        playSettlementFeedback()
        if precision { setPrecision(false) }
        publishInteraction(false)
        refreshInk()
    }

    private func playSoftFeedback(intensity: CGFloat) {
        guard window != nil else { return }
        softFeedback.impactOccurred(intensity: intensity)
        softFeedback.prepare()
        lastHapticTime = CACurrentMediaTime()
    }

    private func playSettlementFeedback() {
        guard needsSettlementFeedback else { return }
        needsSettlementFeedback = false
        playSoftFeedback(intensity: 0.4)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    @objc private func holdChanged(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            beginPrecisionHold()
        } else if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
            if !scrollView.isDragging && !scrollView.isDecelerating { finishInteraction() }
        }
    }

    @objc private func panChanged(_ gesture: UIPanGestureRecognizer) {
        stationaryHoldTask?.cancel()
        stationaryHoldTask = nil
        guard !precision, gesture.state == .began || gesture.state == .changed else { return }
        // The normal long press fails once a swipe travels beyond its slop.
        // A pause in that same swipe should still enter detailed control.
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.scrollView.isDragging, !self.precision else { return }
            self.beginPrecisionHold()
        }
        stationaryHoldTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
    }

    private func beginPrecisionHold() {
        guard !precision else { return }
        stationaryHoldTask?.cancel()
        stationaryHoldTask = nil
        let heldValue = min(CGFloat(maximum), max(CGFloat(minimum), liveValue))
        publishInteraction(true)
        centeringTappedValue = false
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        feedback.prepare()
        playSoftFeedback(intensity: 0.4)
        precisionPanTranslation = scrollView.panGestureRecognizer.translation(in: scrollView).x
        setPrecision(true, anchor: heldValue)
    }

    private func setPrecision(_ enabled: Bool, anchor: CGFloat? = nil) {
        precision = enabled
        scaleFrom = pointsPerUnit
        scaleTo = enabled ? 80 : unit.defaultSpacing
        scaleAnchor = anchor ?? min(CGFloat(maximum), max(CGFloat(minimum), liveValue))
        scaleStart = CACurrentMediaTime()
        changingScale = true
        // Establish the caught value immediately, before another pan callback
        // or the first display-link frame can reuse an old offset.
        applyScale(pointsPerUnit)
        if UIAccessibility.isReduceMotionEnabled {
            applyScale(scaleTo)
            changingScale = false
        } else {
            startDisplayLink()
        }
        refreshInk()
    }

    private func applyScale(_ value: CGFloat) {
        pointsPerUnit = value
        configureContent()
        scrollView.contentOffset.x = offset(for: scaleAnchor)
        refreshInk()
    }

    private func updatePrecisionAnchorFromPan() {
        guard let previousTranslation = precisionPanTranslation else { return }
        let translation = scrollView.panGestureRecognizer.translation(in: scrollView).x
        scaleAnchor = min(CGFloat(maximum), max(CGFloat(minimum),
            scaleAnchor - (translation - previousTranslation) / pointsPerUnit))
        precisionPanTranslation = translation
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(animateInk))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func animateInk() {
        let now = CACurrentMediaTime()
        if changingScale {
            let progress = min(1, (now - scaleStart) / 0.24)
            let eased = CGFloat(1 - pow(1 - progress, 3))
            // Preserve finger movement while the ruler expands around the marker.
            if precisionPanTranslation != nil, scrollView.isTracking {
                updatePrecisionAnchorFromPan()
            } else {
                scaleAnchor = min(CGFloat(maximum), max(CGFloat(minimum), liveValue))
            }
            applyScale(scaleFrom + (scaleTo - scaleFrom) * eased)
            // Returning to the coarse scale must retain a precise selection,
            // such as 101 lb, until the next drag actually changes the value.
            if progress == 1 { changingScale = false }
        }
        ink.flashes = ink.flashes.filter { now - $0.value < 0.55 }
        if let pulseStarted = ink.selectionPulseStarted, now - pulseStarted >= 0.24 {
            ink.selectionPulseStarted = nil
        }
        refreshInk()
        if !changingScale && ink.flashes.isEmpty && ink.selectionPulseStarted == nil && !ink.isAnimatingLabelSettlement && !ink.isAnimatingMarkerTransition {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    override func accessibilityIncrement() { adjustAccessibility(by: 1) }
    override func accessibilityDecrement() { adjustAccessibility(by: -1) }

    private func adjustAccessibility(by delta: Double) {
        setValue(selectedValue + delta)
        onChange?(selectedValue)
    }
}

private final class FitnessRulerInkView: UIView {
    /// Replaces the orange accent, e.g. blue while the set is still a suggestion.
    var customAccent: UIColor?
    private var accent: UIColor { customAccent ?? .fitnessRulerAccent }
    var labelsAtBottom = false
    var minorLabelsCloser = false
    var tickAlignment = FitnessRulerTickAlignment.bottom
    var unit = FitnessRulerUnit.pounds
    var personalRecord: Int?
    var previousValue: Int?
    var recentValues: [Int] = []
    var bestEverValues: [Int] = []
    var value: CGFloat = 100
    var pointsPerUnit: CGFloat = 10
    var selectedValue: Double = 100
    var selectionIsSettled = true {
        didSet {
            guard oldValue != selectionIsSettled else { return }
            labelSettlementFrom = labelSettlementProgress
            labelSettlementTo = selectionIsSettled ? 1 : 0
            labelSettlementStarted = CACurrentMediaTime()
        }
    }
    // Direct selections lift immediately; dragging reserves the full lift for settlement.
    var liftsLabelImmediately = false
    private var labelSettlementFrom: CGFloat = 1
    private var labelSettlementTo: CGFloat = 1
    private var labelSettlementStarted: CFTimeInterval = 0

    var isAnimatingLabelSettlement: Bool {
        !liftsLabelImmediately && !UIAccessibility.isReduceMotionEnabled && labelSettlementFrom != labelSettlementTo
            && CACurrentMediaTime() - labelSettlementStarted < 0.18
    }

    private var labelSettlementProgress: CGFloat {
        if liftsLabelImmediately { return 1 }
        guard !UIAccessibility.isReduceMotionEnabled else { return labelSettlementTo }
        let progress = CGFloat(min(1, max(0, (CACurrentMediaTime() - labelSettlementStarted) / 0.18)))
        let eased = progress * progress * (3 - 2 * progress)
        return labelSettlementFrom + (labelSettlementTo - labelSettlementFrom) * eased
    }
    var flashes: [Double: CFTimeInterval] = [:]
    var selectionPulseStarted: CFTimeInterval?
    private var markerTapTargets: [Double: CGRect] = [:]

    func markedValue(at point: CGPoint) -> Double? {
        markerTapTargets
            .filter { $0.value.insetBy(dx: -3, dy: -6).contains(point) }
            .min { abs($0.value.midX - point.x) < abs($1.value.midX - point.x) }?.key
    }

    private static let recentDotImage = UIImage(
        systemName: "circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 5, weight: .semibold)
    )!
    private static let recentTimerImage = UIImage(
        systemName: "clock.arrow.circlepath",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
    )!
    private var recentMarkers: [Double: FitnessRulerRecentMarkerView] = [:]
    private var recentMarkerTransitions: [Double: FitnessRulerMarkerTransition] = [:]
    var onMarkerTransitionStarted: (() -> Void)?

    var isAnimatingMarkerTransition: Bool {
        let now = CACurrentMediaTime()
        return historyAppearances.values.contains { $0.isAnimating(at: now) }
            || (!UIAccessibility.isReduceMotionEnabled && recentMarkerTransitions.values.contains { $0.isAnimating(at: now) })
    }
    private var historyAppearances: [Double: FitnessRulerHistoryAppearance] = [:]
    private var hasRenderedHistory = false

    private func reconcileHistory(at now: CFTimeInterval) {
        let records = Set((bestEverValues + [personalRecord].compactMap { $0 }).map(Double.init))
        let recents = Set((recentValues + [previousValue].compactMap { $0 }).map(Double.init))
        let desired = records.union(recents)
        for tick in desired.union(historyAppearances.keys) {
            let visible = desired.contains(tick)
            var appearance = historyAppearances[tick] ?? FitnessRulerHistoryAppearance(visible: !hasRenderedHistory)
            if visible {
                appearance.isRecord = records.contains(tick)
                appearance.isRecent = recents.contains(tick)
            }
            let changed = appearance.update(visible: visible, at: now)
            if !visible && !appearance.isAnimating(at: now) {
                historyAppearances.removeValue(forKey: tick)
                recentMarkers.removeValue(forKey: tick)?.removeFromSuperview()
                trophyMarkers.removeValue(forKey: tick)?.removeFromSuperview()
                recentMarkerTransitions.removeValue(forKey: tick)
                trophyMarkerSelections.removeValue(forKey: tick)
            } else {
                historyAppearances[tick] = appearance
            }
            if changed { onMarkerTransitionStarted?() }
        }
        hasRenderedHistory = true
    }

    private var trophyMarkers: [Double: UIImageView] = [:]
    private var trophyMarkerSelections: [Double: Bool] = [:]

    private func updateRecentMarker(tick: Double, frame: CGRect, progress: CGFloat, opacity: CGFloat, scale: CGFloat = 1) {
        let marker: FitnessRulerRecentMarkerView
        if let existing = recentMarkers[tick] {
            marker = existing
        } else {
            marker = FitnessRulerRecentMarkerView(dot: Self.recentDotImage, clock: Self.recentTimerImage)
            recentMarkers[tick] = marker
            addSubview(marker)
        }
        // Follow the same per-frame geometry as the label. A separate UIView
        // animation would lag behind the live scroll offset and selection lift.
        marker.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        marker.center = CGPoint(x: frame.midX, y: frame.midY)
        marker.transform = CGAffineTransform(scaleX: scale, y: scale)
        marker.alpha = opacity
        marker.isHidden = false
        marker.tintColor = accent
        marker.setProgress(progress)
    }

    private func updateTrophyMarker(tick: Double, frame: CGRect, selected: Bool, opacity: CGFloat, scale: CGFloat = 1) {
        let marker: UIImageView
        if let existing = trophyMarkers[tick] {
            marker = existing
        } else {
            marker = UIImageView()
            marker.contentMode = .center
            marker.isUserInteractionEnabled = false
            trophyMarkers[tick] = marker
            addSubview(marker)
        }
        marker.bounds = CGRect(origin: .zero, size: frame.size)
        marker.center = CGPoint(x: frame.midX, y: frame.midY)
        marker.transform = CGAffineTransform(scaleX: scale, y: scale)
        marker.alpha = opacity
        marker.isHidden = false
        marker.tintColor = accent
        guard trophyMarkerSelections[tick] != selected else { return }
        let image = UIImage(
            systemName: "trophy.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: selected ? 12 : 10, weight: .semibold)
        )!
        if trophyMarkerSelections[tick] == nil || UIAccessibility.isReduceMotionEnabled {
            marker.image = image
        } else {
            marker.setSymbolImage(image, contentTransition: .replace)
        }
        trophyMarkerSelections[tick] = selected
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: FitnessRulerInkView, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let orange = accent.resolvedColor(with: traitCollection)
        // The selection pulse brightens the accent; keep the warm amber for orange.
        let pulseColor = customAccent.map { $0.resolvedColor(with: traitCollection).interpolated(to: .white, fraction: 0.35) }
            ?? UIColor(red: 1, green: 0.68, blue: 0.18, alpha: 1)
        // Keep the selected tick and marker on the same accent as the value
        // label. The transient crossing flash below should not darken it.
        let selectionColor = orange
        let systemLabelFont = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let tickFont = systemLabelFont.fontDescriptor.withDesign(.rounded).map {
            UIFont(descriptor: $0, size: 13)
        } ?? systemLabelFont
        let fine = pointsPerUnit > 25
        let step = unit == .reps && fine ? 0.25 : unit.step(expanded: fine)
        let spacing = CGFloat(step) * pointsPerUnit
        let center = bounds.midX
        let triangleBounds = CGRect(x: center - 5, y: 58, width: 10, height: 9)
        func labelBaseY(for tick: Double) -> CGFloat {
            let base: CGFloat = labelsAtBottom ? 70 : 12
            guard minorLabelsCloser, tick.truncatingRemainder(dividingBy: 5) != 0 else { return base }
            // Bottom labels retain clearance from the fixed selection pointer.
            return base + (labelsAtBottom ? -2 : 4)
        }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let first = max(0, Int(floor((value - center / pointsPerUnit) / CGFloat(step))))
        let last = min(Int(unit.maximum / step), Int(ceil((value + center / pointsPerUnit) / CGFloat(step))))
        let now = CACurrentMediaTime()
        reconcileHistory(at: now)
        let pulseRemaining = selectionPulseStarted.map { max(0, min(1, 1 - (now - $0) / 0.24)) } ?? 0
        let pulseProgress = pulseRemaining * pulseRemaining * (3 - 2 * pulseRemaining)
        markerTapTargets.removeAll(keepingCapacity: true)
        var visibleRecentMarkers = Set<Double>()
        var visibleTrophyMarkers = Set<Double>()
        if first <= last {
            // Give history markers priority over ordinary ruler labels. Their
            // attached icons need extra room, so reserve that space first.
            var specialLabels: [(tick: Double, bounds: CGRect, priority: Int)] = []
            for index in first...last {
                let tick = Double(index) * step
                let isRecord = historyAppearances[tick]?.isRecord ?? false
                let isRecent = historyAppearances[tick]?.isRecent ?? false
                guard isRecord || isRecent else { continue }
                let x = center + (CGFloat(tick) - value) / CGFloat(step) * spacing
                let label = "\(Int(tick))" as NSString
                let size = label.size(withAttributes: [.font: tickFont])
                let selected = abs(tick - selectedValue) < step / 2 && selectionIsSettled
                var transition = recentMarkerTransitions[tick] ?? FitnessRulerMarkerTransition(selected: selected)
                let changed = transition.update(selected: selected, at: now)
                if isRecent && !isRecord {
                    recentMarkerTransitions[tick] = transition
                    if changed && !reduceMotion { onMarkerTransitionStarted?() }
                }
                // Reserve the full clock slot even while showing the dot.
                let markerWidth: CGFloat = 12
                let markerGap: CGFloat = 2
                let trophyWidth: CGFloat = selected ? 12 : 10
                let leadingMarkerSpacing: CGFloat = isRecord ? trophyWidth + 2.8 : markerWidth + markerGap
                let labelWidth = size.width + ((isRecord || isRecent) ? leadingMarkerSpacing : 0)
                // Center the entire symbol-and-number group over its tick.
                let groupX = x - labelWidth / 2
                let bounds = CGRect(x: groupX, y: labelBaseY(for: tick), width: labelWidth, height: size.height)
                let isSelected = abs(tick - selectedValue) < step / 2
                let priority = isSelected ? 3 : (isRecord ? 2 : 1)
                specialLabels.append((tick, bounds.insetBy(dx: -2, dy: 0), priority))
            }
            specialLabels.sort {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return abs($0.bounds.midX - center) < abs($1.bounds.midX - center)
            }
            var reservedLabelBounds: [CGRect] = []
            var visibleSpecialTicks = Set<Double>()
            for candidate in specialLabels where !reservedLabelBounds.contains(where: { $0.intersects(candidate.bounds) }) {
                visibleSpecialTicks.insert(candidate.tick)
                reservedLabelBounds.append(candidate.bounds)
            }

            for index in first...last {
                let tick = Double(index) * step
                let isDecorativeTick = unit == .reps && tick.truncatingRemainder(dividingBy: 1) != 0
                let isHalfPoundTick = unit == .pounds && fine && tick.truncatingRemainder(dividingBy: 1) != 0
                let isMajorTick = tick.truncatingRemainder(dividingBy: 5) == 0
                let isPrevious = previousValue.map { tick == Double($0) } ?? false
                let isRecord = historyAppearances[tick]?.isRecord ?? false
                let isRecent = historyAppearances[tick]?.isRecent ?? false
                let isNumberedTick = isPrevious || isRecord || isRecent || (fine
                    ? tick.truncatingRemainder(dividingBy: 1) == 0
                    : tick.truncatingRemainder(dividingBy: 5) == 0)
                let x = center + (CGFloat(tick) - value) / CGFloat(step) * spacing
                // Ticks follow the live position; labels stay quieter until settlement.
                let liftProximity = max(0, 1 - abs(x - center) / spacing)
                let easedLiftProximity = liftProximity * liftProximity * (3 - 2 * liftProximity)
                let lift = reduceMotion ? 0 : 6 * easedLiftProximity
                let edge = min(x, bounds.width - x)
                let fade = max(0, min(1, (edge - 5) / 42))
                let edgeBlur = max(0, min(1, (32 - edge) / 28)) * 6
                let flash: Double
                if reduceMotion, let flashedAt = flashes[tick] {
                    flash = now - flashedAt < 0.55 ? 1 : 0
                } else if let flashedAt = flashes[tick] {
                    let age = now - flashedAt
                    let attack = max(0, min(1, age / 0.09))
                    let release = max(0, min(1, (0.55 - age) / 0.46))
                    let easedAttack = attack * attack * (3 - 2 * attack)
                    let easedRelease = release * release * (3 - 2 * release)
                    flash = easedAttack * easedRelease
                } else {
                    flash = 0
                }
                let isSelectedTick = abs(tick - selectedValue) < step / 2
                let selectedPulse = isSelectedTick ? pulseProgress : 0
                let baseTickColor = (isSelectedTick
                    ? selectionColor
                    : (tick < selectedValue ? UIColor.label : UIColor.systemGray3))
                    .resolvedColor(with: traitCollection)
                // Crossed ticks retain a soft orange afterglow that eases out;
                // the active tick stays on its stable accent color.
                let tickColor = baseTickColor.interpolated(
                    to: orange,
                    fraction: isSelectedTick ? 0 : flash * 0.82
                ).interpolated(to: pulseColor, fraction: selectedPulse * 0.9)
                context.saveGState()
                context.setAlpha(fade * (isMajorTick || isSelectedTick ? 1 : 0.85))
                if edgeBlur > 0.5 {
                    // Draw only the blurred shadow at the tick's position;
                    // move the sharp source outside the visible canvas.
                    context.setShadow(offset: CGSize(width: -10_000, height: 0), blur: edgeBlur, color: tickColor.cgColor)
                    context.translateBy(x: 10_000, y: 0)
                }
                context.setStrokeColor(tickColor.cgColor)
                context.setLineWidth(2.5 + selectedPulse * 0.7)
                context.setLineCap(.round)
                let tickBottom: CGFloat = 57
                let originalTop: CGFloat = ((isDecorativeTick || isHalfPoundTick)
                    ? 48
                    : (isMajorTick ? 28 : 38))
                let pulseLift: CGFloat = reduceMotion ? 0 : 5 * selectedPulse
                // During scrolling, cap the label's spatial lift at 2pt and pulse
                // at 0.5pt. Ease into the full lift once momentum has stopped.
                let labelLift = lift * (1 / 3 + 2 / 3 * labelSettlementProgress)
                let labelPulseLift = pulseLift * (0.1 + 0.9 * labelSettlementProgress)
                let tickHeight = (tickBottom - originalTop) * 0.75
                let tickTop = tickAlignment.top(for: tickHeight) - pulseLift
                context.move(to: CGPoint(x: x, y: tickTop - lift))
                context.addLine(to: CGPoint(x: x, y: tickTop + tickHeight - lift))
                context.strokePath()
                context.setAlpha(fade)
                if isNumberedTick {
                    let label = "\(Int(tick))" as NSString
                    let size = label.size(withAttributes: [.font: tickFont])
                    let hasSpecialIcon = isRecord || isRecent
                    let showsTimer = isSelectedTick && selectionIsSettled
                    let markerProgress = reduceMotion ? (showsTimer ? CGFloat(1) : 0)
                        : (recentMarkerTransitions[tick]?.progress(at: now) ?? 0)
                    let markerWidth: CGFloat = 12
                    let markerGap: CGFloat = 2
                    let selectedMarker = isSelectedTick && selectionIsSettled
                    let trophyWidth: CGFloat = selectedMarker ? 12 : 10
                    let leadingMarkerSpacing: CGFloat = isRecord ? trophyWidth + 2.8 : markerWidth + markerGap
                    let labelBounds = CGRect(
                        x: x - (size.width + (hasSpecialIcon ? leadingMarkerSpacing : 0)) / 2,
                        y: labelBaseY(for: tick) - (labelsAtBottom ? 0 : labelLift + labelPulseLift),
                        width: size.width + (hasSpecialIcon ? leadingMarkerSpacing : 0),
                        height: size.height
                    ).insetBy(dx: -2, dy: 0)
                    let isVisible = hasSpecialIcon
                        ? (visibleSpecialTicks.contains(tick) || historyAppearances[tick]?.visible == false)
                        : !reservedLabelBounds.contains(where: { $0.intersects(labelBounds) })
                    guard isVisible else {
                        context.restoreGState()
                        continue
                    }
                    if hasSpecialIcon && historyAppearances[tick]?.visible == true { markerTapTargets[tick] = labelBounds }
                    // Blend into selection as the number approaches the marker.
                    // Unlike the tick trail, this only affects the active tick.
                    let selectionProximity = max(0, 1 - abs(x - center) / (spacing / 2))
                    let selectionBlend = reduceMotion
                        ? (isSelectedTick ? 1 : 0)
                        : selectionProximity * selectionProximity * (3 - 2 * selectionProximity)
                    let restingLabelColor = (tick < selectedValue ? UIColor.label : UIColor.systemGray3)
                        .resolvedColor(with: traitCollection)
                    let labelColor = restingLabelColor.interpolated(to: orange, fraction: selectionBlend)
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: tickFont,
                        .foregroundColor: labelColor
                    ]
                    let labelOrigin = CGPoint(
                        x: x - size.width / 2 + (hasSpecialIcon ? leadingMarkerSpacing / 2 : 0),
                        y: labelBaseY(for: tick) - (labelsAtBottom ? 0 : labelLift + labelPulseLift)
                    )
                    // Carry fractional scroll coordinates in the graphics
                    // transform so text tracks the same smooth path as ink.
                    context.saveGState()
                    let appearance = historyAppearances[tick]?.sample(at: now) ?? (opacity: CGFloat(1), scale: CGFloat(1))
                    let groupCenter = CGPoint(x: x, y: labelOrigin.y + size.height / 2)
                    context.setAlpha(fade * appearance.opacity)
                    context.translateBy(x: groupCenter.x, y: groupCenter.y)
                    context.scaleBy(x: appearance.scale, y: appearance.scale)
                    context.translateBy(x: labelOrigin.x - groupCenter.x, y: labelOrigin.y - groupCenter.y)
                    label.draw(at: .zero, withAttributes: attributes)
                    context.restoreGState()

                    if isRecord || isRecent {
                        let iconSize: CGFloat = isRecord ? trophyWidth : 12
                        var iconBounds = CGRect(
                            x: labelOrigin.x - leadingMarkerSpacing,
                            y: labelOrigin.y + (size.height - iconSize) / 2 + (isRecent && !isRecord ? 1 : 0),
                            width: isRecord ? iconSize : markerWidth,
                            height: iconSize
                        )
                        // Scale the symbol and number around one shared anchor.
                        iconBounds.origin.x += (iconBounds.midX - groupCenter.x) * (appearance.scale - 1)
                        iconBounds.origin.y += (iconBounds.midY - groupCenter.y) * (appearance.scale - 1)
                        if isRecord {
                            visibleTrophyMarkers.insert(tick)
                            updateTrophyMarker(tick: tick, frame: iconBounds,
                                               selected: selectedMarker, opacity: fade * appearance.opacity, scale: appearance.scale)
                        } else {
                            let markerEdge = min(iconBounds.midX, bounds.width - iconBounds.midX)
                            let markerFade = max(0, min(1, (markerEdge - 5) / 42))
                            let markerBlur = max(0, min(1, (32 - markerEdge) / 28)) * 6
                            if markerBlur > 0.5 {
                                // Edge symbols use the same blurred-shadow rendering
                                // as the ink and text; the central image view retains
                                // the dot-to-timer symbol transition.
                                context.saveGState()
                                if edgeBlur > 0.5 { context.translateBy(x: -10_000, y: 0) }
                                context.setAlpha(markerFade)
                                context.setShadow(offset: CGSize(width: -10_000, height: 0),
                                                  blur: markerBlur, color: orange.cgColor)
                                context.translateBy(x: 10_000, y: 0)
                                // Use the same blend at the edges as in the live
                                // marker view, so crossing the blur boundary is continuous.
                                for (image, size, alpha) in [
                                    (Self.recentDotImage, 5 * appearance.scale * (1 - 0.25 * markerProgress), 1 - markerProgress),
                                    (Self.recentTimerImage, 12 * appearance.scale * (0.75 + 0.25 * markerProgress), markerProgress)
                                ] {
                                    context.setAlpha(markerFade * alpha * appearance.opacity)
                                    let imageBounds = CGRect(x: iconBounds.midX - size / 2,
                                                             y: iconBounds.midY - size / 2,
                                                             width: size, height: size)
                                    image.withTintColor(orange, renderingMode: .alwaysOriginal)
                                        .draw(in: imageBounds)
                                }
                                context.restoreGState()
                            } else {
                                visibleRecentMarkers.insert(tick)
                                updateRecentMarker(tick: tick, frame: iconBounds,
                                                   progress: markerProgress, opacity: markerFade * appearance.opacity, scale: appearance.scale)
                            }
                        }
                    }
                }
                context.restoreGState()
            }
        }
        for (tick, marker) in recentMarkers where !visibleRecentMarkers.contains(tick) {
            marker.isHidden = true
        }
        for (tick, marker) in trophyMarkers where !visibleTrophyMarkers.contains(tick) {
            marker.isHidden = true
        }
        context.saveGState()
        // A fixed upward marker stays still while the ruler passes over it.
        UIImage(systemName: "triangle.fill")?
            .withTintColor(selectionColor, renderingMode: .alwaysOriginal)
            .draw(in: triangleBounds)
        context.restoreGState()
    }
}

/// Keep departing history alive until its exit completes, and retarget rapid changes
/// from the current opacity and scale instead of restarting a pop animation.
private struct FitnessRulerHistoryAppearance {
    var isRecord = false
    var isRecent = false
    private(set) var visible: Bool
    private var fromOpacity: CGFloat
    private var fromScale: CGFloat
    private var started: CFTimeInterval = -.infinity

    init(visible: Bool) {
        self.visible = visible
        fromOpacity = visible ? 1 : 0
        fromScale = visible ? 1 : 0.9
    }

    mutating func update(visible target: Bool, at now: CFTimeInterval) -> Bool {
        guard visible != target else { return false }
        let current = sample(at: now)
        fromOpacity = current.opacity
        fromScale = current.scale
        visible = target
        started = now
        return true
    }

    func sample(at now: CFTimeInterval) -> (opacity: CGFloat, scale: CGFloat) {
        let age = max(0, now - started)
        let targetOpacity: CGFloat = visible ? 1 : 0
        let targetScale: CGFloat = visible ? 1 : 0.9
        let t = CGFloat(min(1, age / 0.18))
        let eased = t * t * (3 - 2 * t)
        let opacity = fromOpacity + (targetOpacity - fromOpacity) * eased
        guard !UIAccessibility.isReduceMotionEnabled else { return (opacity, 1) }
        if !visible { return (opacity, fromScale + (targetScale - fromScale) * eased) }
        guard age < 0.5 else { return (opacity, 1) }
        // Damped spring: mass 1, stiffness 100, damping 10. Applied to a
        // small 10% scale change, the overshoot stays below 2% of label size.
        let frequency = sqrt(75.0)
        let response = 1 - exp(-5 * age) * (cos(frequency * age) + 5 / frequency * sin(frequency * age))
        return (opacity, fromScale + (1 - fromScale) * CGFloat(response))
    }

    func isAnimating(at now: CFTimeInterval) -> Bool {
        now - started < (visible && !UIAccessibility.isReduceMotionEnabled ? 0.5 : 0.18)
    }
}

/// Retarget from the current progress, including when a tap interrupts scrolling.
private struct FitnessRulerMarkerTransition {
    private var from: CGFloat
    private var to: CGFloat
    private var started: CFTimeInterval = 0
    private let duration: CFTimeInterval = 0.18

    init(selected: Bool) {
        from = selected ? 1 : 0
        to = from
    }

    mutating func update(selected: Bool, at now: CFTimeInterval) -> Bool {
        let target: CGFloat = selected ? 1 : 0
        guard target != to else { return false }
        from = progress(at: now)
        to = target
        started = now
        return true
    }

    func progress(at now: CFTimeInterval) -> CGFloat {
        let t = CGFloat(min(1, max(0, (now - started) / duration)))
        let eased = t * t * (3 - 2 * t)
        return from + (to - from) * eased
    }

    func isAnimating(at now: CFTimeInterval) -> Bool {
        from != to && now - started < duration
    }
}

private final class FitnessRulerRecentMarkerView: UIView {
    private let dot: UIImageView
    private let clock: UIImageView

    init(dot: UIImage, clock: UIImage) {
        self.dot = UIImageView(image: dot)
        self.clock = UIImageView(image: clock)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        tintColor = .fitnessRulerAccent
        self.dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        self.clock.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        self.dot.center = CGPoint(x: 6, y: 6)
        self.clock.center = CGPoint(x: 6, y: 6)
        addSubview(self.dot)
        addSubview(self.clock)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setProgress(_ progress: CGFloat) {
        dot.alpha = 1 - progress
        clock.alpha = progress
        dot.transform = CGAffineTransform(scaleX: 1 - 0.25 * progress, y: 1 - 0.25 * progress)
        clock.transform = CGAffineTransform(scaleX: 0.75 + 0.25 * progress, y: 0.75 + 0.25 * progress)
    }
}

extension EnvironmentValues {
    /// Accent for ruler values, ticks and markers; `nil` uses the orange accent.
    @Entry var fitnessRulerAccent: UIColor? = nil
}

extension UIColor {
    static var fitnessRulerBackground: UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
    }

    static var fitnessRulerAccent: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1, green: 0.51, blue: 0.12, alpha: 1)
                : UIColor(red: 0.72, green: 0.31, blue: 0, alpha: 1)
        }
    }

    fileprivate func interpolated(to other: UIColor, fraction: Double) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var targetR: CGFloat = 0, targetG: CGFloat = 0, targetB: CGFloat = 0, targetA: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        other.getRed(&targetR, green: &targetG, blue: &targetB, alpha: &targetA)
        let t = CGFloat(fraction)
        return UIColor(red: r + (targetR - r) * t, green: g + (targetG - g) * t, blue: b + (targetB - b) * t, alpha: 1)
    }
}

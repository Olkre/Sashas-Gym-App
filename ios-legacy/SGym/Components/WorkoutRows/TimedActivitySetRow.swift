import SwiftUI

/// The time-first editor used for activities (for example basketball) and
/// holds (for example hangs). `WorkoutSet.reps` stores elapsed seconds and
/// `WorkoutSet.weight` stores the 0...100 effort/quality score.
struct TimedActivitySetRow: View {
    enum Mode: Equatable {
        case activity
        case hold

        var intensityLabel: String { self == .activity ? "Effort" : "Quality" }
        var tint: Color { self == .activity ? .mint : .purple }
    }

    private enum ExpandedCard: Equatable {
        case time, effort, comment
    }

    let setNumber: Int
    @Binding var set: WorkoutSet
    let mode: Mode
    let isReadOnly: Bool
    let canRemove: Bool
    var duplicate: () -> Void
    var add: () -> Void = {}
    var remove: () -> Void

    @State private var expandedCard: ExpandedCard?
    @State private var isTimerRunning = false
    @State private var timerStartedAt: Date?
    @State private var transientEffortValue: Double?
    @FocusState private var isCommentFocused: Bool

    private var committedDuration: Int {
        max(0, Int(self.set.reps.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
    }

    private var effortValue: Int {
        min(max(Int(self.set.weight.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0, 0), 100)
    }

    private var commentPreview: String {
        let trimmed = self.set.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "None" : trimmed
    }

    var body: some View {
        VStack(spacing: 10) {
            timeCard
            effortCard
            commentsCard

            if !isReadOnly {
                actionButtons
            }
        }
        .accessibilityIdentifier("timed-set-\(setNumber)")
        .onChange(of: expandedCard) { _, newValue in
            isCommentFocused = newValue == .comment
        }
        .onChange(of: set.weight) { _, newValue in
            guard transientEffortValue != nil else { return }
            transientEffortValue = Double(newValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        .onDisappear { stopTimer() }
    }

    private var timeCard: some View {
        TimedMetricCard {
            Button {
                guard !isReadOnly else { return }
                if isTimerRunning {
                    stopTimer()
                    return
                }
                toggleExpanded(.time)
            } label: {
                cardHeader("Time") {
                    ValuePill {
                        if isTimerRunning, let timerStartedAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let elapsed = max(0, Int(context.date.timeIntervalSince(timerStartedAt)))
                                CompactDurationText(seconds: committedDuration + elapsed, isLive: true)
                            }
                        } else {
                            CompactDurationText(seconds: committedDuration)
                        }
                    }
                }
            }
            .buttonStyle(PressScaleButtonStyle(pressedScale: 0.985))
            .disabled(isReadOnly)
            .accessibilityLabel("Time")
            .accessibilityValue(TimedDurationFormatting.compactPhrase(seconds: committedDuration))

            if expandedCard == .time, !isReadOnly, !isTimerRunning {
                HStack(spacing: 4) {
                    timerButton
                    DurationWheelPicker(secondsText: $set.reps)
                        .frame(maxWidth: .infinity)
                        .frame(height: DurationWheelPicker.height)
                }
                .padding(.top, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.9), value: expandedCard == .time)
        .animation(.easeOut(duration: 0.18), value: isTimerRunning)
    }

    private var effortCard: some View {
        TimedMetricCard {
            Button {
                guard !isReadOnly else { return }
                toggleExpanded(.effort)
            } label: {
                cardHeader(mode.intensityLabel) {
                    ValuePill {
                        CompactPercentText(value: effortValue, isEmpty: set.weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .buttonStyle(PressScaleButtonStyle(pressedScale: 0.985))
            .disabled(isReadOnly)
            .accessibilityLabel(mode.intensityLabel)
            .accessibilityValue(
                set.weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "unset"
                    : "\(effortValue) percent"
            )

            if expandedCard == .effort, !isReadOnly {
                Slider(value: transientEffortBinding, in: 0...100, step: 1) { isEditing in
                    if isEditing {
                        transientEffortValue = Double(effortValue)
                    } else {
                        commitTransientEffort()
                    }
                }
                    .tint(AppTheme.primaryText)
                    .sensoryFeedback(
                        .selection,
                        trigger: Int((transientEffortValue ?? Double(effortValue)) / 5)
                    )
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityHidden(true)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.9), value: expandedCard == .effort)
    }

    private var commentsCard: some View {
        TimedMetricCard {
            Button {
                guard !isReadOnly else { return }
                toggleExpanded(.comment)
            } label: {
                cardHeader("Comments") {
                    ValuePill {
                        HStack(spacing: 6) {
                            Image(systemName: "message.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText.opacity(0.72))
                            Text(commentPreview)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .buttonStyle(PressScaleButtonStyle(pressedScale: 0.985))
            .disabled(isReadOnly)
            .accessibilityLabel("Comments")
            .accessibilityValue(commentPreview)

            if expandedCard == .comment {
                TextField("Add a comment", text: $set.comment, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($isCommentFocused)
                    .disabled(isReadOnly)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.9), value: expandedCard == .comment)
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            circularAction("square.on.square.fill", label: "Duplicate") {
                WorkoutHaptics.mediumImpact()
                duplicate()
            }
            circularAction("plus", label: "Add") {
                WorkoutHaptics.mediumImpact()
                add()
            }
            circularAction("delete.left.fill", label: "Delete") {
                remove()
            }
            .disabled(!canRemove)
            .opacity(canRemove ? 1 : 0.35)
        }
        .padding(.top, 4)
        .padding(.trailing, 2)
    }

    private var timerButton: some View {
        Button(action: startTimer) {
            Image(systemName: "play.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(AppTheme.accent, in: Circle())
        }
        .buttonStyle(PressScaleButtonStyle(pressedScale: 0.92))
        .accessibilityLabel("Start timer")
        .padding(.leading, 2)
    }

    private func cardHeader<Value: View>(_ title: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
            Spacer(minLength: 8)
            value()
        }
        .contentShape(Rectangle())
    }

    private func circularAction(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.regular)
        .accessibilityLabel(label)
    }

    private var transientEffortBinding: Binding<Double> {
        Binding(
            get: { transientEffortValue ?? Double(effortValue) },
            set: { newValue in
                transientEffortValue = min(max(newValue, 0), 100)
            }
        )
    }

    private func commitTransientEffort() {
        guard let transientEffortValue else { return }
        let committedValue = min(max(Int(transientEffortValue.rounded()), 0), 100)
        self.transientEffortValue = nil
        guard committedValue != effortValue || set.weight.isEmpty else { return }
        set.weight = String(committedValue)
    }

    private func toggleExpanded(_ card: ExpandedCard) {
        WorkoutHaptics.selection()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
            expandedCard = expandedCard == card ? nil : card
        }
    }

    private func startTimer() {
        guard !isReadOnly else { return }
        WorkoutHaptics.mediumImpact()
        if set.isGhostDraft {
            set.isGhostDraft = false
        }
        timerStartedAt = .now
        withAnimation(.easeOut(duration: 0.18)) {
            expandedCard = nil
            isTimerRunning = true
        }
    }

    private func stopTimer() {
        guard isTimerRunning, let timerStartedAt else { return }
        WorkoutHaptics.lightImpact()
        let elapsed = max(0, Int(Date().timeIntervalSince(timerStartedAt)))
        let total = committedDuration + elapsed
        set.reps = total == 0 ? "" : String(total)
        self.timerStartedAt = nil
        withAnimation(.easeOut(duration: 0.18)) {
            isTimerRunning = false
        }
    }
}

private struct TimedMetricCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.dashboardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct ValuePill<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AppTheme.controlSurface, in: Capsule())
    }
}

private struct CompactDurationText: View {
    var seconds: Int
    var isLive = false

    var body: some View {
        let parts = TimedDurationFormatting.components(from: max(0, seconds))
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if parts.hours > 0 {
                unitPair(parts.hours, "h")
            }
            if parts.hours > 0 || parts.minutes > 0 {
                unitPair(parts.minutes, "m")
            }
            unitPair(parts.seconds, "s")
        }
        .foregroundStyle(isLive ? AppTheme.accent : AppTheme.primaryText)
        .contentTransition(.numericText())
        .animation(isLive ? .easeOut(duration: 0.18) : nil, value: seconds)
    }

    private func unitPair(_ value: Int, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("\(value)")
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
            Text(unit)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

private struct CompactPercentText: View {
    var value: Int
    var isEmpty: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("\(value)")
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(isEmpty ? Color.secondary : AppTheme.primaryText)
            Text("%")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

private struct DurationWheelPicker: UIViewRepresentable {
    @Binding var secondsText: String

    static let height: CGFloat = 128
    static let hourCount = 24
    private static let minuteCount = 60
    private static let secondCount = 60

    func makeCoordinator() -> Coordinator {
        Coordinator(secondsText: $secondsText)
    }

    func makeUIView(context: Context) -> NestedScrollPickerView {
        let picker = NestedScrollPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.backgroundColor = .clear
        picker.clipsToBounds = true
        context.coordinator.apply(seconds(from: secondsText), to: picker, animated: false)
        return picker
    }

    func updateUIView(_ picker: NestedScrollPickerView, context: Context) {
        context.coordinator.secondsText = $secondsText
        let seconds = seconds(from: secondsText)
        if context.coordinator.displayedSeconds != seconds {
            context.coordinator.apply(seconds, to: picker, animated: false)
        }
    }

    private func seconds(from text: String) -> Int {
        TimedDurationFormatting.seconds(fromText: text)
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var secondsText: Binding<String>
        var displayedSeconds = 0

        private let valueFont = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        private let unitFont = UIFont.systemFont(ofSize: 13, weight: .semibold)

        init(secondsText: Binding<String>) {
            self.secondsText = secondsText
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 3 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            switch component {
            case 0: DurationWheelPicker.hourCount
            case 1: DurationWheelPicker.minuteCount
            default: DurationWheelPicker.secondCount
            }
        }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat {
            36
        }

        func pickerView(
            _ pickerView: UIPickerView,
            attributedTitleForRow row: Int,
            forComponent component: Int
        ) -> NSAttributedString? {
            let unit: String
            switch component {
            case 0: unit = "hr"
            case 1: unit = "min"
            default: unit = "sec"
            }

            let title = NSMutableAttributedString(
                string: "\(row)",
                attributes: [
                    .font: valueFont,
                    .foregroundColor: UIColor.label,
                ]
            )
            title.append(
                NSAttributedString(
                    string: "  \(unit)",
                    attributes: [
                        .font: unitFont,
                        .foregroundColor: UIColor.secondaryLabel,
                    ]
                )
            )
            return title
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            WorkoutHaptics.selection()
            let hours = pickerView.selectedRow(inComponent: 0)
            let minutes = pickerView.selectedRow(inComponent: 1)
            let seconds = pickerView.selectedRow(inComponent: 2)
            let total = TimedDurationFormatting.seconds(hours: hours, minutes: minutes, seconds: seconds)
            displayedSeconds = total
            secondsText.wrappedValue = total == 0 ? "" : String(total)
        }

        func apply(_ totalSeconds: Int, to picker: UIPickerView, animated: Bool) {
            let components = TimedDurationFormatting.components(from: totalSeconds)
            displayedSeconds = TimedDurationFormatting.seconds(
                hours: components.hours,
                minutes: components.minutes,
                seconds: components.seconds
            )
            picker.selectRow(components.hours, inComponent: 0, animated: animated)
            picker.selectRow(components.minutes, inComponent: 1, animated: animated)
            picker.selectRow(components.seconds, inComponent: 2, animated: animated)
        }
    }
}

/// UIPickerView whose inner tables win over an enclosing SwiftUI ScrollView.
private final class NestedScrollPickerView: UIPickerView {
    private weak var lockedParentScroll: UIScrollView?
    private var lockedTables: [ObjectIdentifier] = []

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: DurationWheelPicker.height)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            self?.lockParentScrollIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        lockParentScrollIfNeeded()
    }

    private func lockParentScrollIfNeeded() {
        guard window != nil, let parent = enclosingPlainScrollView() else { return }
        let tables = pickerTables()
        let tableIDs = tables.map(ObjectIdentifier.init)
        let parentChanged = lockedParentScroll !== parent
        let tablesChanged = tableIDs != lockedTables
        guard parentChanged || tablesChanged else { return }

        for table in tables {
            parent.panGestureRecognizer.require(toFail: table.panGestureRecognizer)
        }
        lockedParentScroll = parent
        lockedTables = tableIDs
    }

    private func pickerTables() -> [UITableView] {
        var tables: [UITableView] = []
        var stack: [UIView] = subviews
        while let view = stack.popLast() {
            if let table = view as? UITableView {
                tables.append(table)
            }
            stack.append(contentsOf: view.subviews)
        }
        return tables
    }

    private func enclosingPlainScrollView() -> UIScrollView? {
        var current: UIView? = superview
        while let view = current {
            if let scrollView = view as? UIScrollView,
               !(scrollView is UITableView),
               !(scrollView is UICollectionView) {
                return scrollView
            }
            current = view.superview
        }
        return nil
    }
}

private enum TimedDurationFormatting {
    static func seconds(fromText text: String) -> Int {
        max(0, Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
    }

    static func components(from seconds: Int) -> (hours: Int, minutes: Int, seconds: Int) {
        let clamped = max(0, seconds)
        let hours = min(clamped / 3600, DurationWheelPicker.hourCount - 1)
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        return (hours, minutes, secs)
    }

    static func seconds(hours: Int, minutes: Int, seconds: Int) -> Int {
        hours * 3600 + minutes * 60 + seconds
    }

    static func compactPhrase(seconds: Int) -> String {
        let parts = components(from: max(0, seconds))
        var tokens: [String] = []
        if parts.hours > 0 { tokens.append("\(parts.hours) hours") }
        if parts.hours > 0 || parts.minutes > 0 { tokens.append("\(parts.minutes) minutes") }
        tokens.append("\(parts.seconds) seconds")
        return tokens.joined(separator: " ")
    }
}

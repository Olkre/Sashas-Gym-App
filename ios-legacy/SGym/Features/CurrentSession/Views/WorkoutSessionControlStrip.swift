import SwiftUI

struct WorkoutSessionControlStrip: View {
    static let summaryZoomID = "session-summary"

    private enum SessionPicker: String, Identifiable {
        case date
        case startTime
        case endTime

        var id: String { rawValue }

        var title: String {
            switch self {
            case .date: "Session date"
            case .startTime: "Start time"
            case .endTime: "End time"
            }
        }

        var components: DatePickerComponents {
            self == .date ? [.date] : [.hourAndMinute]
        }
    }

    @State private var isStartTimePickerPresented = false
    @State private var draftStartDate = Date()
    @State private var activeSessionPicker: SessionPicker?
    @State private var sessionPickerDraftDate = Date()
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    let namespace: Namespace.ID
    var confirmation: SessionEndConfirmation
    let sessionStartDate: Date?
    let sessionEndDate: Date?
    let breakDurationSeconds: TimeInterval
    let breakEndDate: Date?
    let updateBreakEndDate: (Date?) -> Void
    var updateSessionDate: ((Date) -> Void)?
    var updateSessionStartDate: ((Date) -> Void)?
    var updateSessionEndDate: ((Date) -> Void)?
    var isEditingCompletedSession = false
    let finish: () -> Void

    var body: some View {
        Group {
            if isEditingCompletedSession {
                editSessionControls
            } else {
                liveSessionControls
            }
        }
        // Keep edit-mode Start/End pickers from widening the whole session scroll column.
        .frame(maxWidth: .infinity)
        .sheet(item: $activeSessionPicker) { picker in
            sessionDateTimePicker(for: picker)
        }
    }

    private var editSessionControls: some View {
        sessionTimeEditors
    }

    private var liveSessionControls: some View {
        HStack(spacing: 4) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                breakTimerButton(now: context.date)
            }
            .layoutPriority(0)

            TimelineView(.periodic(from: sessionStartDate ?? .now, by: 60)) { context in
                Button {
                    draftStartDate = sessionStartDate ?? context.date
                    isStartTimePickerPresented = true
                } label: {
                    elapsedTimeView(now: context.date)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Change session start time. \(startedText)")
                .sheet(isPresented: $isStartTimePickerPresented) {
                    NavigationStack {
                        DatePicker(
                            "Start time",
                            selection: $draftStartDate,
                            displayedComponents: [.hourAndMinute]
                        )
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.dashboardBackground)
                        .navigationTitle("Start time")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") {
                                    isStartTimePickerPresented = false
                                }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Save") {
                                    updateSessionStartDate?(draftStartDate)
                                    isStartTimePickerPresented = false
                                }
                            }
                        }
                    }
                    .presentationDetents([.height(320)])
                    .presentationDragIndicator(.visible)
                }
            }
            .layoutPriority(1)

            Button {
                if confirmation.isConfirming {
                    finish()
                } else {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                        confirmation.isConfirming = true
                    }
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: confirmation.isConfirming ? "checkmark.circle.fill" : "stop.circle.fill")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(endSessionTint)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: confirmation.isConfirming)

                    Text(confirmation.isConfirming ? "Confirm" : "End Session")
                        .font(.system(size: 13.47, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .contentTransition(.opacity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                }
                .frame(maxWidth: .infinity, minHeight: 65)
                .endSessionControlSurface(isConfirming: confirmation.isConfirming)
            }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: Self.summaryZoomID, in: namespace)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("session-scroll"))
            } action: { frame in
                confirmation.buttonFrame = frame
            }
            .accessibilityLabel(confirmation.isConfirming ? "Confirm ending session" : "End session")
            .accessibilityHint(confirmation.isConfirming ? "Tap again to end this session" : "Double tap to confirm")
            .layoutPriority(0)
        }
    }

    private var sessionTimeEditors: some View {
        GeometryReader { proxy in
            let availableWidth = max(0, proxy.size.width - 8)

            HStack(spacing: 4) {
                sessionDateEditor
                    .frame(width: availableWidth * 0.40)

                sessionTimeEditor(
                    picker: .startTime,
                    label: "Start",
                    date: sessionStartDate ?? Date()
                )
                .frame(width: availableWidth * 0.30)

                sessionTimeEditor(
                    picker: .endTime,
                    label: "End",
                    date: sessionEndDate ?? sessionStartDate ?? Date()
                )
                .frame(width: availableWidth * 0.30)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 65, maxHeight: 65)
    }

    private var sessionDateEditor: some View {
        Button {
            presentSessionPicker(.date, initialDate: sessionDate)
        } label: {
            VStack(spacing: 2) {
                Text("Date")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(sessionEditorLabelTint)

                Text(sessionDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(AppTheme.controlSurface, in: Capsule())
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 65)
            .workoutControlSurface()
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Session date")
        .accessibilityHint("Opens the session date picker")
    }

    private var sessionDate: Date {
        Calendar.current.startOfDay(for: sessionStartDate ?? sessionEndDate ?? Date())
    }

    private func sessionTimeEditor(
        picker: SessionPicker,
        label: String,
        date: Date
    ) -> some View {
        Button {
            presentSessionPicker(picker, initialDate: date)
        } label: {
            VStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(sessionEditorLabelTint)

                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(AppTheme.controlSurface, in: Capsule())
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 65)
            .workoutControlSurface()
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) time")
        .accessibilityHint("Opens the \(label.lowercased()) time picker")
    }

    private var sessionEditorLabelTint: Color {
        usesCustomActivityColor
            ? ActivityColorSettings.bodyMapColor(at: 0.96, from: higherActivityHex)
            : Color(uiColor: .systemOrange)
    }

    private func presentSessionPicker(_ picker: SessionPicker, initialDate: Date) {
        sessionPickerDraftDate = initialDate
        activeSessionPicker = picker
    }

    private func sessionDateTimePicker(for picker: SessionPicker) -> some View {
        NavigationStack {
            DatePicker(
                picker.title,
                selection: $sessionPickerDraftDate,
                displayedComponents: picker.components
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .tint(AppTheme.accent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.dashboardBackground)
            .navigationTitle(picker.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.dashboardBackground, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        activeSessionPicker = nil
                    }
                    .foregroundStyle(AppTheme.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveSessionPicker(picker)
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.dashboardBackground)
    }

    private func saveSessionPicker(_ picker: SessionPicker) {
        switch picker {
        case .date:
            updateSessionDate?(sessionPickerDraftDate)
        case .startTime:
            updateSessionStartDate?(sessionPickerDraftDate)
        case .endTime:
            updateSessionEndDate?(sessionPickerDraftDate)
        }
        activeSessionPicker = nil
    }

    private var startedText: String {
        guard let sessionStartDate else {
            return "Started --"
        }

        return "Started \(Self.startFormatter.string(from: sessionStartDate))"
    }

    private func timeText(now: Date) -> String {
        let totalMinutes = Int(elapsedSeconds(now: now) / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        let minutesText = "\(minutes) \(minutes == 1 ? "min" : "mins")"
        guard hours > 0 else { return minutesText }
        return "\(hours) \(hours == 1 ? "hour" : "hours") \(minutesText)"
    }

    private func elapsedSeconds(now: Date) -> TimeInterval {
        guard let sessionStartDate else {
            return 0
        }

        return max(0, (sessionEndDate ?? now).timeIntervalSince(sessionStartDate))
    }

    private func remainingBreakTime(now: Date) -> TimeInterval? {
        guard let breakEndDate else {
            return nil
        }

        return breakEndDate.timeIntervalSince(now)
    }

    @ViewBuilder
    private func breakTimerButton(now: Date) -> some View {
        let remainingBreakTime = remainingBreakTime(now: now)

        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            toggleBreakTimer(now: now)
        } label: {
            VStack(spacing: 4) {
                if let remainingBreakTime {
                    Text(Self.breakTimeText(from: remainingBreakTime))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(
                            remainingBreakTime < 0
                                ? overdueBreakTint
                                : activeBreakTint
                        )
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                        .contentTransition(.numericText(countsDown: remainingBreakTime >= 0))
                        .animation(.smooth(duration: 0.24, extraBounce: 0), value: Int(remainingBreakTime.rounded(.down)))

                    Text("Reset")
                        .font(.system(size: 13.47, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                } else {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(activeBreakTint)

                    Text(inactiveBreakText)
                        .font(.system(size: 13.47, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                }
            }
            .id(remainingBreakTime == nil)
            .transition(.breakTimerState)
            .animation(.bouncy(duration: 0.42, extraBounce: 0.18), value: remainingBreakTime == nil)
            .frame(maxWidth: .infinity, minHeight: 65)
            .workoutControlSurface()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(remainingBreakTime == nil ? inactiveAccessibilityLabel : "Reset break timer")
    }

    private func elapsedTimeView(now: Date) -> some View {
        VStack(spacing: 0) {
            Text(startedText)
                .font(.system(size: 13.47, weight: .semibold, design: .rounded))
                .foregroundStyle(startedLabelTint)
                .lineLimit(1)
                .minimumScaleFactor(0.74)

            Text(timeText(now: now))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: false))
                .animation(.smooth(duration: 0.24, extraBounce: 0), value: Int(elapsedSeconds(now: now) / 60))
                .lineLimit(1)
                .minimumScaleFactor(0.74)
        }
        .padding(.horizontal, 12)
        .frame(width: 146, height: 65)
        .workoutControlSurface()
    }

    private func toggleBreakTimer(now: Date) {
        withAnimation(.bouncy(duration: 0.42, extraBounce: 0.18)) {
            if breakEndDate != nil {
                updateBreakEndDate(nil)
            } else {
                updateBreakEndDate(now.addingTimeInterval(breakDurationSeconds))
            }
        }
    }

    private var usesCustomActivityColor: Bool {
        !ActivityColorSettings.isDefaultColor(higherActivityHex)
    }

    private var activeBreakTint: Color {
        usesCustomActivityColor
            ? ActivityColorSettings.bodyMapColor(at: 0.90, from: higherActivityHex)
            : Color(red: 0.157, green: 0.639, blue: 1)
    }

    private var overdueBreakTint: Color {
        usesCustomActivityColor
            ? ActivityColorSettings.bodyMapColor(at: 1, from: higherActivityHex)
            : Color(red: 0.969, green: 0, blue: 0.145)
    }

    private var startedLabelTint: Color {
        usesCustomActivityColor
            ? ActivityColorSettings.bodyMapColor(at: 0.96, from: higherActivityHex)
            : Color(red: 0.757, green: 0.427, blue: 0)
    }

    private var endSessionTint: Color {
        usesCustomActivityColor
            ? ActivityColorSettings.bodyMapColor(at: 1, from: higherActivityHex)
            : Color(red: 0.969, green: 0, blue: 0.145)
    }

    private var inactiveBreakText: String {
        if breakDurationSeconds < 60 {
            return "\(Int(breakDurationSeconds)) sec break"
        }

        let minutes = breakDurationSeconds / 60.0
        if minutes.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(minutes)) min break"
        }

        return String(format: "%.1f min break", minutes)
    }

    private var inactiveAccessibilityLabel: String {
        if breakDurationSeconds < 60 {
            return "Start \(Int(breakDurationSeconds)) second break"
        }

        let minutes = breakDurationSeconds / 60.0
        if minutes.truncatingRemainder(dividingBy: 1) == 0 {
            return "Start \(Int(minutes)) minute break"
        }

        return String(format: "Start %.1f minute break", minutes)
    }

    private static let startFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mma"
        return formatter
    }()

    private static func breakTimeText(from interval: TimeInterval) -> String {
        let totalSeconds = Int(abs(interval).rounded(.down))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        let prefix = interval < 0 ? "-" : ""
        return "\(prefix)\(minutes):\(String(format: "%02d", seconds))"
    }
}

private extension View {
    func endSessionControlSurface(isConfirming: Bool) -> some View {
        background(AppTheme.surface, in: .rect(cornerRadius: 20))
            .overlay {
                if isConfirming {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.red.opacity(0.16))
                }
            }
    }

    func workoutControlSurface() -> some View {
        background(AppTheme.surface, in: .rect(cornerRadius: 20))
    }
}

private extension AnyTransition {
    static var breakTimerState: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .bottom)
                .combined(with: .modifier(
                    active: WorkoutTimerBlurModifier(radius: 10, opacity: 0),
                    identity: WorkoutTimerBlurModifier(radius: 0, opacity: 1)
                )),
            removal: .move(edge: .top)
                .combined(with: .modifier(
                    active: WorkoutTimerBlurModifier(radius: 8, opacity: 0),
                    identity: WorkoutTimerBlurModifier(radius: 0, opacity: 1)
                ))
        )
    }
}

private struct WorkoutTimerBlurModifier: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .blur(radius: radius)
            .opacity(opacity)
    }
}

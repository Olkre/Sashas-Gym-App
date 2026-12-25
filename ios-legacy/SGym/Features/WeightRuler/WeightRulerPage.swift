import SwiftUI

struct WeightRulerPage: View {
    @State private var sets = [RulerPreviewSet(), RulerPreviewSet(weight: 105, reps: 10, isSuggested: true)]
    @State private var beamOptions = SuggestedBeamOptions()
    @State private var beamClock = SuggestedBeamClock()
    @State private var expandedSetID: UUID?
    @State private var labelsAtBottom = false
    @State private var minorLabelsCloser = false
    @State private var tickAlignment = FitnessRulerTickAlignment.bottom
    private let bestWeight: Double = 150
    @State private var celebratedWeights: [UUID: Double] = [:]
    // Demo history is newest first, with different rep benchmarks for each weight.
    private let repHistory: [(weight: Double, reps: Int)] = [
        (100, 8), (105, 6), (135, 3), (150, 2),
        (100, 15), (105, 10), (135, 8), (150, 4)
    ]
    @State private var celebratedReps: [UUID: (weight: Double, reps: Int)] = [:]
    @State private var pendingCelebrationSetIDs = Set<UUID>()
    @State private var interactingSetIDs = Set<UUID>()
    @State private var celebrationTask: Task<Void, Never>?
    @State private var toastRecords: [PreviewRecord] = []
    @State private var showPRToast = false
    @State private var prToast = Toast.personalRecord(value: "", previousBest: "")
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 8) {
                    VStack(spacing: 8) {
                        ForEach(sets) { set in
                            let binding = setBinding(for: set)
                            SetRulerPicker(weight: binding.weight, reps: binding.reps, personalRecord: nil,
                                           repHistory: repHistory,
                                           recentWeights: [135, 100], bestEverWeights: [Int(bestWeight)],
                                           setNumber: (sets.firstIndex(where: { $0.id == set.id }) ?? 0) + 1,
                                           isExpanded: Binding(
                                               get: { expandedSetID == set.id },
                                               set: { expanded in
                                                   if expanded { expandedSetID = set.id }
                                                   else if expandedSetID == set.id { expandedSetID = nil }
                                               }
                                           ),
                                           onCopy: {
                                               if set.isSuggested { acceptSuggestion(id: set.id) }
                                               else { copySet(id: set.id) }
                                           },
                                           onRemove: { removeSet(id: set.id) },
                                           isSuggested: set.isSuggested,
                                           onInteractionChanged: { active in
                                               if active {
                                                   interactingSetIDs.insert(set.id)
                                                   celebrationTask?.cancel()
                                               } else {
                                                   interactingSetIDs.remove(set.id)
                                                   scheduleCelebration(id: set.id)
                                               }
                                           },
                                           onReplayPersonalRecord: { unit in replayCelebration(id: set.id, unit: unit) },
                                           backgroundColor: cardBackground, suggestedBeam: beamOptions, suggestedBeamClock: beamClock, labelsAtBottom: labelsAtBottom, minorLabelsCloser: minorLabelsCloser, tickAlignment: tickAlignment)
                                .transition(SetRulerPicker.expansionTransition(reduceMotion: reduceMotion))
                                .zIndex(1)
                                .onChange(of: set.weight) { oldValue, newValue in
                                    if oldValue != newValue { acceptSuggestion(id: set.id, feedback: false) }
                                    scheduleCelebration(id: set.id)
                                }
                                .onChange(of: set.reps) { oldValue, newValue in
                                    if oldValue != newValue { acceptSuggestion(id: set.id, feedback: false) }
                                    scheduleCelebration(id: set.id)
                                }
                        }
                        RulerAddSetButton(reflectsInlineValues: reflectsInlineValues,
                                          reflectsSuggestion: reflectsSuggestion,
                                          beamOptions: beamOptions, beamClock: beamClock, action: addSet)
                        RulerHistoryLegend()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 24)
                    Toggle("Numbers below ticks", isOn: $labelsAtBottom)
                        .font(.subheadline)
                        .tint(Color(uiColor: .fitnessRulerAccent))
                    Toggle("Minor numbers closer to ticks", isOn: $minorLabelsCloser)
                        .font(.subheadline)
                        .tint(Color(uiColor: .fitnessRulerAccent))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tick alignment")
                            .font(.subheadline)
                        Picker("Tick alignment", selection: $tickAlignment) {
                            ForEach(FitnessRulerTickAlignment.allCases) { alignment in
                                Text(alignment.rawValue).tag(alignment)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.top, 12)
                    beamControls
                }
                .frame(width: max(0, min(420, geometry.size.width - 28)))
                .frame(minHeight: max(0, geometry.size.height - 48), alignment: .top)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, 24)
            }
        }
        .background((colorScheme == .dark ? Color.black : Color(uiColor: .systemGroupedBackground)).ignoresSafeArea())
        .navigationTitle("Weight & Reps")
        .navigationBarTitleDisplayMode(.inline)
        .dynamicIslandToast(isPresented: $showPRToast, value: prToast, autoDismissAfter: 6)
        .onDisappear { celebrationTask?.cancel() }
    }

    private var reflectsInlineValues: Bool {
        guard let neighbor = sets.last, !sets.contains(where: { $0.isSuggested }) else { return false }
        return expandedSetID != neighbor.id
    }

    private var reflectsSuggestion: Bool {
        guard let neighbor = sets.last else { return false }
        return neighbor.isSuggested && expandedSetID != neighbor.id && beamOptions.glow > 0
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color(white: 0.12) : Color(uiColor: .secondarySystemGroupedBackground)
    }

    private var beamControls: some View {
        DisclosureGroup("Beam controls") {
            VStack(spacing: 16) {
                Picker("Palette", selection: $beamOptions.palette) {
                    ForEach(SuggestedBeamPalette.allCases) { palette in
                        Text(palette.rawValue).tag(palette)
                    }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Suggested value color")
                    Picker("Suggested value color", selection: $beamOptions.valueColor) {
                        ForEach(SuggestedValueColor.allCases) { color in
                            Text(color.rawValue).tag(color)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                beamSlider("Speed", value: $beamOptions.speed, range: 0.05...3, suffix: "×")
                beamSlider("Strength", value: $beamOptions.strength, range: 0...1)
                beamSlider("Glow", value: $beamOptions.glow, range: 0...2)
                Toggle("Animate", isOn: $beamOptions.animated)
                Button("Reset to defaults") { beamOptions = SuggestedBeamOptions() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 12)
        }
        .font(.subheadline)
        .tint(Color(uiColor: .fitnessRulerAccent))
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .padding(.top, 12)
    }

    private func beamSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String = "") -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2))) + suffix)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range) { Text(title) }
        }
    }

    // A removed row may still receive callbacks while its exit transition runs.
    // Resolve by identity; never retain an array-index binding across mutations.
    private func setBinding(for snapshot: RulerPreviewSet) -> Binding<RulerPreviewSet> {
        Binding(
            get: { sets.first(where: { $0.id == snapshot.id }) ?? snapshot },
            set: { updated in
                guard let index = sets.firstIndex(where: { $0.id == snapshot.id }) else { return }
                sets[index] = updated
            }
        )
    }

    private func bestReps(at weight: Double) -> Int? {
        HistoricalSet.bestReps(at: weight, performances: repHistory)
    }

    private func scheduleCelebration(id: UUID) {
        // Keep every changed row pending while another ruler is interacting or
        // collapsing. A later callback must not replace an earlier row's PR.
        if sets.contains(where: { $0.id == id && !$0.isSuggested }) {
            pendingCelebrationSetIDs.insert(id)
        }
        celebrationTask?.cancel()
        guard interactingSetIDs.isEmpty, !pendingCelebrationSetIDs.isEmpty else { return }
        celebrationTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(300)) }
            catch { return }
            guard !Task.isCancelled, interactingSetIDs.isEmpty else { return }
            let pending = pendingCelebrationSetIDs
            pendingCelebrationSetIDs.removeAll()
            var records: [PreviewRecord] = []
            var updatedToastRecords = toastRecords
            for set in sets where pending.contains(set.id) && !set.isSuggested {
                if set.weight <= bestWeight {
                    // The demo uses fixed historical records. Returning below
                    // one re-arms its celebration for the next crossing.
                    celebratedWeights.removeValue(forKey: set.id)
                } else {
                    let value = "\(WeightRulerPicker.numberString(set.weight)) lb"
                    if celebratedWeights[set.id] == nil {
                        records.append(PreviewRecord(setID: set.id, unit: .pounds, value: value,
                                                     previous: "\(WeightRulerPicker.numberString(bestWeight)) lb"))
                    } else if let index = updatedToastRecords.firstIndex(where: { $0.setID == set.id && $0.unit == .pounds }) {
                        // Editing an existing PR updates its notification without
                        // replacing its identity or restarting its confetti.
                        updatedToastRecords[index].value = value
                    }
                    celebratedWeights[set.id] = set.weight
                }
                if let historicalBest = bestReps(at: set.weight), set.reps > historicalBest {
                    let prior = celebratedReps[set.id]
                    let best = prior?.weight == set.weight ? (prior?.reps ?? historicalBest) : historicalBest
                    if set.reps > best {
                        records.append(PreviewRecord(setID: set.id, unit: .reps, value: "\(set.reps) reps", previous: "\(best) reps"))
                        celebratedReps[set.id] = (weight: set.weight, reps: set.reps)
                    }
                } else {
                    celebratedReps.removeValue(forKey: set.id)
                }
            }
            guard !records.isEmpty else {
                if showPRToast {
                    toastRecords = updatedToastRecords
                    prToast.message = recordMessage(updatedToastRecords)
                }
                return
            }
            toastRecords = records
            WorkoutHaptics.success()
            prToast = .personalRecord(value: records.map(\.value).joined(separator: " / "), previousBest: records.map(\.previous).joined(separator: " / "))
            showPRToast = true
        }
    }

    private func recordMessage(_ records: [PreviewRecord]) -> String {
        "\(records.map(\.value).joined(separator: " / ")) · Previous best: \(records.map(\.previous).joined(separator: " / "))"
    }

    private func replayCelebration(id: UUID, unit: FitnessRulerUnit) {
        guard let set = sets.first(where: { $0.id == id }) else { return }
        let record: PreviewRecord
        switch unit {
        case .pounds:
            guard set.weight > bestWeight else { return }
            record = PreviewRecord(setID: id, unit: unit, value: "\(WeightRulerPicker.numberString(set.weight)) lb",
                                   previous: "\(WeightRulerPicker.numberString(bestWeight)) lb")
        case .reps:
            guard let best = bestReps(at: set.weight), set.reps > best else { return }
            record = PreviewRecord(setID: id, unit: unit, value: "\(set.reps) reps", previous: "\(best) reps")
        }
        toastRecords = [record]
        prToast = .personalRecord(value: record.value, previousBest: record.previous)
        WorkoutHaptics.success()
        showPRToast = true
    }

    private var setAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.34, bounce: 0.1)
    }

    private func addSet() {
        let lastSet = sets.last(where: { !$0.isSuggested })
        let newSet = RulerPreviewSet(weight: lastSet?.weight ?? 100, reps: lastSet?.reps ?? 10)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        withAnimation(setAnimation) {
            rejectSuggestion()
            sets.append(newSet)
            expandedSetID = newSet.id
        }
    }

    private func copySet(id: UUID) {
        guard let index = sets.firstIndex(where: { $0.id == id }) else { return }
        let original = sets[index]
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        withAnimation(setAnimation) {
            sets.insert(RulerPreviewSet(weight: original.weight, reps: original.reps), at: index + 1)
            rejectSuggestion()
        }
    }

    private func rejectSuggestion() {
        if sets.contains(where: { $0.isSuggested && $0.id == expandedSetID }) {
            expandedSetID = nil
        }
        sets.removeAll { $0.isSuggested }
    }

    private func removeSet(id: UUID) {
        pendingCelebrationSetIDs.remove(id)
        interactingSetIDs.remove(id)
        celebratedWeights.removeValue(forKey: id)
        celebratedReps.removeValue(forKey: id)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        withAnimation(setAnimation) {
            if expandedSetID == id { expandedSetID = nil }
            sets.removeAll { $0.id == id }
        }
    }

    private func acceptSuggestion(id: UUID, feedback: Bool = true) {
        guard let index = sets.firstIndex(where: { $0.id == id }), sets[index].isSuggested else { return }
        if feedback {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        }
        withAnimation(setAnimation) {
            // Keep the row and editor alive so typing or dragging can continue uninterrupted.
            sets[index].isSuggested = false
        }
    }

}

private struct PreviewRecord {
    let setID: UUID
    let unit: FitnessRulerUnit
    var value: String
    let previous: String
}

private struct RulerPreviewSet: Identifiable {
    let id = UUID()
    var weight: Double = 100
    var reps = 10
    var isSuggested = false
}

#Preview {
    NavigationStack { WeightRulerPage() }
}

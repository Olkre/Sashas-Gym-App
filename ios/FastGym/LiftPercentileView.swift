import SwiftUI

struct LiftPercentileView: View {
    let lift: LiftPercentile
    let exerciseName: String
    let unit: WeightUnit
    let account: String?
    let exerciseID: String
    let loadProfile: () async -> LiftPercentileProfile
    let refreshHistory: () async -> [HistorySession]?
    let onClose: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editing: Field?
    @State private var history: [HistorySession]
    @State private var population: LiftPercentile.Population
    @State private var sex: LiftPercentile.Sex?
    @State private var bodyWeight: String
    @State private var age: String
    @State private var manualMax: LiftPercentilePreferences.ManualMax?
    @State private var maxOverride: String?
    @State private var editedMax = false
    @State private var editedSex = false
    @State private var editedBodyWeight = false
    @State private var comparison: LiftPercentilePreferences.Comparison?
    @State private var loading = false
    @State private var attempt = 0
    @State private var message: String?

    private enum Field: Hashable { case bodyWeight, maxWeight, age }

    private var accent: Color { Color(uiColor: Theme.accent) }
    private var ageValue: Int? {
        guard let value = Int(age.trimmingCharacters(in: .whitespaces)), (18...80).contains(value) else { return nil }
        return value
    }
    private var latestEstimate: LiftPercentile.Estimate? {
        lift.latestEstimate(history, bodyWeightLb: number(bodyWeight).map(unit.pounds))
    }
    private var maxWeight: String {
        maxOverride ?? latestEstimate.map { Self.weightText($0.pounds, unit: unit, digits: 1) } ?? ""
    }
    private var input: LiftPercentile.Input? {
        guard let sex, let body = number(bodyWeight), let max = number(maxWeight),
              population != .gym || age.isEmpty || ageValue != nil else { return nil }
        return .init(sex: sex, bodyWeight: body, maxWeight: max, unit: unit, population: population,
                     age: population == .gym ? ageValue : nil)
    }
    private var result: LiftPercentile.Result? {
        guard let comparison, comparison.input == input, comparison.result.isValid else { return nil }
        return comparison.result
    }

    init(lift: LiftPercentile, exerciseName: String, unit: WeightUnit, account: String?,
         exerciseID: String, history: [HistorySession], loadProfile: @escaping () async -> LiftPercentileProfile,
         refreshHistory: @escaping () async -> [HistorySession]?, onClose: @escaping () -> Void = {}) {
        self.lift = lift
        self.exerciseName = exerciseName
        self.unit = unit
        self.account = account
        self.exerciseID = exerciseID
        self.loadProfile = loadProfile
        self.refreshHistory = refreshHistory
        self.onClose = onClose
        let saved = LiftPercentilePreferences.load(account: account)
        let exercise = saved.exercises[exerciseID]
        let estimate = lift.latestEstimate(history, bodyWeightLb: saved.bodyWeightLb)
        let manual = exercise?.manualMax.flatMap { $0.superseded(by: estimate) ? nil : $0 }
        _history = State(initialValue: history)
        _population = State(initialValue: lift.hasCompetition ? exercise?.population ?? .gym : .gym)
        _sex = State(initialValue: saved.sex)
        _bodyWeight = State(initialValue: saved.bodyWeightLb.map { Self.weightText($0, unit: unit) } ?? "")
        _age = State(initialValue: saved.age.map { String($0) } ?? "")
        _manualMax = State(initialValue: manual)
        _maxOverride = State(initialValue: manual.map { Self.weightText($0.pounds, unit: unit) })
        _comparison = State(initialValue: exercise?.comparison)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(exerciseName)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let result { resultCard(result) }
                    maxCard
                    cohortCard
                    status
                    Text(AppLanguage.text("Percentiles come from FitnessVolt, which receives the lift, one-rep max, body weight, sex category, and optional age."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: Theme.pageBackground).ignoresSafeArea())
            .navigationTitle(AppLanguage.text("Strength percentile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLanguage.text("Done")) { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(AppLanguage.text("Done")) { editing = nil }
                }
            }
        }
        .tint(accent)
        .task {
            guard let refreshed = await refreshHistory(), !Task.isCancelled else { return }
            history = refreshed
            if !editedMax, manualMax?.superseded(by: latestEstimate) == true {
                manualMax = nil
                maxOverride = nil
            }
        }
        .task {
            let profile = await loadProfile()
            guard !Task.isCancelled else { return }
            prefill(from: profile)
        }
        // Compares on its own once every required field has a value, after a
        // short pause so typing doesn't send a request per keystroke.
        .task(id: AutoCompare(input: input, attempt: attempt)) {
            guard let input, result == nil else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await compare(input)
        }
        .onChange(of: input) { _, _ in
            message = nil
        }
        .onDisappear {
            save()
            onClose()
        }
    }

    private var sexSelection: Binding<LiftPercentile.Sex?> {
        Binding { sex } set: {
            sex = $0
            editedSex = true
        }
    }

    private var bodyWeightText: Binding<String> {
        Binding { bodyWeight } set: {
            bodyWeight = $0
            editedBodyWeight = true
        }
    }

    /// Fills sex category and body weight from the account unless they were changed here.
    /// Nothing is written back to the profile; edits stay in this sheet's own saved answers.
    private func prefill(from profile: LiftPercentileProfile) {
        let saved = LiftPercentilePreferences.load(account: account)
        if !editedSex { sex = saved.prefilledSex(from: profile) }
        if !editedBodyWeight, let pounds = profile.bodyWeightLb {
            bodyWeight = Self.weightText(pounds, unit: unit, digits: 2)
        }
    }

    private var maxCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            let label = lift.includesBodyWeight ? "Total one-rep max" : "One-rep max"
            weightField(label, value: Binding {
                maxWeight
            } set: {
                maxOverride = $0
                editedMax = true
            }, field: .maxWeight)
            .font(.title3.weight(.semibold))

            if let estimate = latestEstimate {
                if maxOverride == nil {
                    let date = estimate.workoutDate.formatted(.dateTime.month(.abbreviated).day().locale(AppLanguage.locale))
                    Label(String(format: AppLanguage.text("Estimated from workout on %@"), date),
                          systemImage: "clock.arrow.circlepath")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        editing = nil
                        maxOverride = nil
                        editedMax = true
                    } label: {
                        Label(AppLanguage.text("Use latest estimate"), systemImage: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(accent)
                }
            }
            if lift.includesBodyWeight {
                Text(AppLanguage.text("Include your body weight plus any added weight."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: Theme.surface), in: .rect(cornerRadius: 22))
    }

    private var cohortCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if lift.hasCompetition {
                Menu {
                    Picker(AppLanguage.text("Population"), selection: $population) {
                        Text(AppLanguage.text(LiftPercentile.Population.gym.rawValue)).tag(LiftPercentile.Population.gym)
                        Text(AppLanguage.text(LiftPercentile.Population.competition.rawValue)).tag(LiftPercentile.Population.competition)
                    }
                } label: {
                    selectionRow("Population", value: AppLanguage.text(population.rawValue), selectable: true)
                }
            } else {
                selectionRow("Population", value: AppLanguage.text(population.rawValue), selectable: false)
            }
            Divider()
            Menu {
                Picker(AppLanguage.text("Sex category"), selection: sexSelection) {
                    Text(AppLanguage.text("Select")).tag(nil as LiftPercentile.Sex?)
                    Text(AppLanguage.text("Female")).tag(LiftPercentile.Sex.female as LiftPercentile.Sex?)
                    Text(AppLanguage.text("Male")).tag(LiftPercentile.Sex.male as LiftPercentile.Sex?)
                }
            } label: {
                let value = sex.map { $0 == .female ? "Female" : "Male" } ?? "Select"
                selectionRow("Sex category", value: AppLanguage.text(value), selectable: true)
            }
            Divider()
            weightField("Body weight", value: bodyWeightText, field: .bodyWeight)
            if population == .gym {
                Divider()
                LabeledContent {
                    TextField("", text: $age, prompt: Text(AppLanguage.text("Optional")))
                        .keyboardType(.numberPad)
                        .focused($editing, equals: .age)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .accessibilityLabel(AppLanguage.text("Age (optional, 18–80)"))
                } label: {
                    Text(AppLanguage.text("Age"))
                }
                .frame(minHeight: 48)
                if !age.isEmpty && ageValue == nil {
                    Text(AppLanguage.text("Enter an age from 18 to 80."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Color(uiColor: Theme.surface), in: .rect(cornerRadius: 22))
    }

    private func selectionRow(_ title: String, value: String, selectable: Bool) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Text(value).multilineTextAlignment(.trailing)
                if selectable {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.secondary)
        } label: {
            Text(AppLanguage.text(title)).foregroundStyle(.primary)
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLanguage.text(title))
        .accessibilityValue(value)
    }

    private func weightField(_ title: String, value: Binding<String>, field: Field) -> some View {
        LabeledContent {
            HStack(spacing: 5) {
                TextField("", text: value, prompt: Text("—"))
                    .keyboardType(.decimalPad)
                    .focused($editing, equals: field)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .accessibilityLabel("\(AppLanguage.text(title)) (\(unit.rawValue))")
                Text(unit.rawValue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        } label: {
            Text(AppLanguage.text(title))
        }
        .frame(minHeight: 48)
    }

    private func resultCard(_ result: LiftPercentile.Result) -> some View {
        let rank = result.percentile.formatted(.number.precision(.fractionLength(0...1)).locale(AppLanguage.locale))
        let share = (result.percentile / 100).formatted(.percent.precision(.fractionLength(0...1)).locale(AppLanguage.locale))
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(AppLanguage.text("Percentile"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(rank)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(format: AppLanguage.text("Percentile %@"), rank))
            .accessibilityAddTraits(.isHeader)
            Text(String(format: AppLanguage.text("Above about %@ of this comparison group."), share))
                .font(.subheadline)
            LiftPercentileCurve(percentile: result.percentile, accent: accent)
                .accessibilityHidden(true)
            Text(AppLanguage.text("Illustrative bell curve"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: AppLanguage.text("%@ comparison results"), result.sampleSize.formatted(.number.locale(AppLanguage.locale))))
                    .font(.subheadline.weight(.semibold))
                Text(AppLanguage.text(population.source))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Link(AppLanguage.text("Powered by FitnessVolt"), destination: LiftPercentile.attribution)
                    .font(.footnote.weight(.medium))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: Theme.surface), in: .rect(cornerRadius: 22))
    }

    private static func weightText(_ pounds: Double, unit: WeightUnit, digits: Int = 4) -> String {
        LiftPercentile.weightText(pounds, unit: unit, digits: digits)
    }

    private func number(_ text: String) -> Double? {
        LiftPercentile.number(text, unit: unit)
    }

    private func save() {
        var saved = LiftPercentilePreferences.load(account: account)
        if editedSex { saved.sex = sex }
        if age.isEmpty || ageValue != nil { saved.age = ageValue }
        if editedBodyWeight {
            if bodyWeight.isEmpty {
                saved.bodyWeightLb = nil
            } else if let weight = number(bodyWeight) {
                saved.bodyWeightLb = unit.pounds(fromDisplayed: weight)
            }
        }

        var exercise = saved.exercises[exerciseID] ?? .init()
        exercise.population = population
        if editedMax, let maxOverride, let weight = number(maxOverride) {
            exercise.manualMax = .init(pounds: unit.pounds(fromDisplayed: weight), workoutDate: latestEstimate?.workoutDate)
        } else if maxOverride == nil || maxOverride == "" {
            exercise.manualMax = nil
        } else {
            exercise.manualMax = manualMax
        }
        exercise.comparison = comparison
        saved.exercises[exerciseID] = exercise
        saved.save(account: account)
    }

    private struct AutoCompare: Equatable {
        let input: LiftPercentile.Input?
        let attempt: Int
    }

    /// What sits under the cards: progress while comparing, a retry after a
    /// failure, or what's still missing before a comparison can run.
    @ViewBuilder private var status: some View {
        if input == nil, let missingHint {
            Text(AppLanguage.text(missingHint))
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else if loading {
            HStack(spacing: 8) {
                ProgressView()
                Text(AppLanguage.text("Comparing…"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityElement(children: .combine)
        } else if let message {
            VStack(alignment: .leading, spacing: 8) {
                Text(AppLanguage.text(message))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
                if result == nil {
                    Button(AppLanguage.text("Try again")) { attempt += 1 }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                }
            }
        }
    }

    private var missingHint: String? {
        if sex == nil { return "Choose a sex category to see your percentile." }
        if number(bodyWeight) == nil { return "Add your body weight to see your percentile." }
        if number(maxWeight) == nil {
            return lift.includesBodyWeight ? "Add your total one-rep max to see your percentile." : "Add your one-rep max to see your percentile."
        }
        return nil // An out-of-range age already shows its own note.
    }

    private func compare(_ input: LiftPercentile.Input) async {
        message = nil
        loading = true
        defer { loading = false }
        do {
            let rank = try await lift.compare(input)
            guard !Task.isCancelled, self.input == input else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                comparison = rank.map { .init(input: input, result: $0) }
            }
            save()
            if rank == nil { message = "No percentile is available for this group." }
        } catch {
            guard !Task.isCancelled, self.input == input else { return }
            message = "Couldn’t load the percentile. Try again."
        }
    }
}

private struct LiftPercentileCurve: View {
    let percentile: Double
    let accent: Color

    private nonisolated static let limit = 3.2
    @ScaledMetric(relativeTo: .caption2) private var markerHeight = 25.0

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let rank = curvePosition
                let markerX = Self.x(rank, width: width)
                Canvas { context, size in
                    let baseline = size.height - 2
                    let plotHeight = baseline - markerHeight - 8
                    let limit = Self.limit
                    func point(_ z: Double) -> CGPoint {
                        CGPoint(x: Self.x(z, width: size.width), y: baseline - exp(-z * z / 2) * plotHeight)
                    }

                    let marker = point(rank)
                    var fill = trace(from: -limit, to: rank, point: point)
                    fill.addLine(to: CGPoint(x: marker.x, y: baseline))
                    fill.addLine(to: CGPoint(x: point(-limit).x, y: baseline))
                    fill.closeSubpath()
                    context.fill(fill, with: .color(accent.opacity(0.16)))

                    var axis = Path()
                    axis.move(to: CGPoint(x: point(-limit).x, y: baseline))
                    axis.addLine(to: CGPoint(x: point(limit).x, y: baseline))
                    context.stroke(axis, with: .color(.secondary.opacity(0.35)))

                    var median = Path()
                    median.move(to: point(0))
                    median.addLine(to: CGPoint(x: point(0).x, y: baseline))
                    context.stroke(median, with: .color(.secondary.opacity(0.45)), style: StrokeStyle(dash: [3, 4]))
                    context.stroke(trace(from: -limit, to: limit, point: point), with: .color(.secondary.opacity(0.5)), lineWidth: 1.5)
                    context.stroke(trace(from: -limit, to: rank, point: point), with: .color(accent), lineWidth: 2.5)

                    var indicator = Path()
                    indicator.move(to: CGPoint(x: marker.x, y: markerHeight))
                    indicator.addLine(to: CGPoint(x: marker.x, y: baseline))
                    context.stroke(indicator, with: .color(accent), lineWidth: 1.5)
                    let dot = Path(ellipseIn: CGRect(x: marker.x - 4, y: marker.y - 4, width: 8, height: 8))
                    context.fill(dot, with: .color(Color(uiColor: Theme.surface)))
                    context.stroke(dot, with: .color(accent), lineWidth: 2)
                }
                Text(AppLanguage.text("You"))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .frame(height: markerHeight)
                    .background(accent.opacity(0.12), in: .capsule)
                    .position(x: min(max(markerX, 24), width - 24), y: markerHeight / 2)
            }
            .frame(height: 96 + markerHeight)
            HStack {
                Text(AppLanguage.text("Lower"))
                Spacer()
                Text(AppLanguage.text("Median"))
                Spacer()
                Text(AppLanguage.text("Higher"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private nonisolated static func x(_ z: Double, width: CGFloat) -> CGFloat {
        5 + (width - 10) * (z + limit) / (2 * limit)
    }

    private func trace(from start: Double, to end: Double, point: (Double) -> CGPoint) -> Path {
        Path { path in
            path.move(to: point(start))
            for step in 1...64 {
                path.addLine(to: point(start + (end - start) * Double(step) / 64))
            }
        }
    }

    /// Place the marker where the illustrative curve has this cumulative area.
    private var curvePosition: Double {
        var lower = -Self.limit
        var upper = Self.limit
        for _ in 0..<20 {
            let middle = (lower + upper) / 2
            let cumulative = (1 + erf(middle / sqrt(2))) / 2
            if cumulative < percentile / 100 { lower = middle } else { upper = middle }
        }
        return (lower + upper) / 2
    }
}

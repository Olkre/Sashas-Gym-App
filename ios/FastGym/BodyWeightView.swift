import SwiftUI
import Charts

private struct BodyWeightEntry: Decodable, Identifiable {
    let id: String
    let weightLb: Double
    let recordedAt: Double
    var date: Date { Date(timeIntervalSince1970: recordedAt / 1000) }
}

private struct BodyWeightProgress: Decodable {
    let entries: [BodyWeightEntry]
}

struct BodyWeightView: View {
    let store: GymStore
    @State private var entries: [BodyWeightEntry] = []
    @State private var loading = true
    @State private var showingEntry = false
    @State private var error: String?
    @State private var range = 30
    @State private var goal: BodyWeightGoal?
    @State private var editingGoal = false
    @State private var goalText = ""
    private let unit = WeightUnit.current

    private var trend: BodyWeightTrend {
        BodyWeightTrend(samples: entries.map { (weightLb: $0.weightLb, date: $0.date) })
    }
    private func formatted(_ pounds: Double) -> String {
        String(format: "%.1f", unit.display(pounds: pounds))
    }
    var body: some View {
        let trend = trend
        return List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("LATEST WEIGHT").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(entries.last.map { formatted($0.weightLb) } ?? "—").font(.system(size: 42, weight: .bold, design: .rounded)).contentTransition(.numericText())
                                Text(unit.rawValue).font(.headline).foregroundStyle(.secondary)
                            }
                            if let latest = entries.last { Text(latest.date, style: .date).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: "scalemass.fill").font(.title2).foregroundStyle(Color.accentColor).padding(14).background(Color.accentColor.opacity(0.12), in: Circle())
                    }
                    Text(BodyWeightCopy.insight(trend, unit: unit)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(Array(trend.lastWeek.enumerated()), id: \.offset) { _, done in
                            Circle().fill(done ? Color.accentColor : Color(uiColor: Theme.controlSurface)).frame(width: 10, height: 10)
                        }
                        Text(trend.streak >= 2 ? BodyWeightCopy.streak(trend.streak) : AppLanguage.text("Last 7 days"))
                            .font(.footnote.weight(.medium)).foregroundStyle(.secondary).padding(.leading, 4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(format: AppLanguage.text("%d of the last 7 days logged"), trend.lastWeek.filter { $0 }.count))
                    Button { showingEntry = true } label: {
                        Label(trend.loggedToday ? "Log weight" : "Log today's weight", systemImage: "plus").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.buttonStyle(.borderedProminent)
                }.padding(.vertical, 8)
            }
            Section("Goal") {
                if let goal, let current = trend.currentLb {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(BodyWeightCopy.goal(goal, currentLb: current, unit: unit)).font(.headline)
                        ProgressView(value: goal.progress(currentLb: current))
                            .tint(goal.reached(currentLb: current) ? .green : .accentColor)
                        HStack {
                            Text(String(format: AppLanguage.text("Start %@"), unit.bodyWeight(goal.startLb)))
                            Spacer()
                            Text(String(format: AppLanguage.text("Goal %@"), unit.bodyWeight(goal.targetLb)))
                        }.font(.footnote).foregroundStyle(.secondary)
                        if let pace = goalPace(goal, trend: trend, currentLb: current) {
                            Label(pace, systemImage: "calendar").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
                Button(goal == nil ? "Set a goal weight" : "Change goal") {
                    goalText = goal.map { formatted($0.targetLb) } ?? ""
                    editingGoal = true
                }.disabled(trend.currentLb == nil)
            }
            progressSection(trend)
            changesSection(trend)
            Section {
                if loading && entries.isEmpty { ProgressView() }
                else if entries.isEmpty { Text("Your measurements will appear here.").foregroundStyle(.secondary) }
                else {
                    ForEach(entries.reversed()) { entry in
                        HStack {
                            Text(entry.date, style: .date)
                            Spacer()
                            Text("\(formatted(entry.weightLb)) \(unit.rawValue)").fontWeight(.semibold).monospacedDigit()
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { delete(entry) }
                        }
                    }
                }
            } header: {
                Text("History")
            } footer: {
                Text("Showing up to your 180 most recent measurements. Swipe left to delete an entry.")
            }
        }
        .navigationTitle("Body weight")
        .refreshable { await load() }
        .task { await load() }
        .alert("Body weight", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .sheet(isPresented: $showingEntry) {
            BodyWeightEntrySheet(store: store, lastWeightLb: entries.last?.weightLb) { Task { await load() } }
                .presentationDetents([.medium])
        }
        .alert("Goal weight", isPresented: $editingGoal) {
            TextField(unit.rawValue, text: $goalText).keyboardType(.decimalPad)
            Button("Save") { saveGoal(startLb: trend.currentLb) }
            if goal != nil { Button("Remove goal", role: .destructive) { setGoal(nil) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Progress is measured from where you are now.") }
    }

    // MARK: Progress

    private func changeColor(_ changeLb: Double) -> Color {
        guard abs(unit.display(pounds: changeLb)) >= 0.05, let goal else { return .primary }
        return goal.isToward(changeLb: changeLb) ? .green : .primary
    }

    private func rangeTitle(_ days: Int) -> String {
        days > 0 ? String(format: AppLanguage.text("Last %d days"), days) : AppLanguage.text("All time")
    }

    /// The selected range: total change, weekly pace, the chart and four figures.
    @ViewBuilder private func progressSection(_ trend: BodyWeightTrend) -> some View {
        let period = trend.period(lastDays: range > 0 ? range : nil)
        Section(AppLanguage.text("Progress")) {
            Picker(AppLanguage.text("Time range"), selection: $range) {
                Text("7D").tag(7); Text("30D").tag(30); Text("90D").tag(90); Text(AppLanguage.text("All")).tag(0)
            }.pickerStyle(.segmented)
            if let period {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rangeTitle(range)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    if let change = period.changeLb {
                        Text(unit.bodyWeightChange(change))
                            .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(changeColor(change))
                            .contentTransition(.numericText())
                    } else {
                        Text(unit.bodyWeight(period.days[0].weightLb)).font(.system(size: 34, weight: .bold, design: .rounded))
                    }
                    Text(paceLine(period)).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .animation(.snappy(duration: 0.25), value: range)
                chart(trend, days: period.days)
                statsGrid(period)
            } else {
                Text(AppLanguage.text("No weigh-ins in this period."))
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 20)
            }
        }
    }

    /// "↓ 0.6 lb a week · from 166.2 lb", or how many weigh-ins the range has.
    private func paceLine(_ period: BodyWeightTrend.Period) -> String {
        var parts: [String] = []
        if let rate = period.weeklyRateLb {
            parts.append(String(format: AppLanguage.text("%@ a week"), unit.bodyWeightChange(rate)))
        }
        if period.changeLb != nil {
            parts.append(String(format: AppLanguage.text("from %@"), unit.bodyWeight(period.days[0].weightLb)))
        } else {
            parts.append(AppLanguage.text("Only one weigh-in in this period"))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func chart(_ trend: BodyWeightTrend, days: [BodyWeightTrend.Day]) -> some View {
        if days.count >= 2 {
            let values = days.flatMap { [unit.display(pounds: $0.weightLb), unit.display(pounds: $0.baselineLb)] }
            let low = values.min() ?? 0
            let high = values.max() ?? 1
            let padding = max((high - low) * 0.2, 1)
            // The goal joins the scale only when it wouldn't flatten the trend.
            let target = goal.map { unit.display(pounds: $0.targetLb) }
                .flatMap { $0 >= low - padding * 8 && $0 <= high + padding * 8 ? $0 : nil }
            Chart {
                ForEach(days) { day in
                    PointMark(x: .value("Date", day.date), y: .value(unit.rawValue, unit.display(pounds: day.weightLb)))
                        .foregroundStyle(Color.accentColor.opacity(trend.hasBaseline ? 0.35 : 1)).symbolSize(24)
                    LineMark(x: .value("Date", day.date), y: .value(unit.rawValue, unit.display(pounds: trend.hasBaseline ? day.baselineLb : day.weightLb)))
                        .interpolationMethod(trend.hasBaseline ? .catmullRom : .linear)
                        .foregroundStyle(Color.accentColor).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let target {
                    RuleMark(y: .value("Goal", target))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text(AppLanguage.text("Goal")).font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartYScale(domain: (min(low, target ?? low) - padding)...(max(high, target ?? high) + padding))
            .frame(height: 180).padding(.vertical, 8)
            .accessibilityLabel("Body weight trend, \(days.count) measurements")
            if trend.hasBaseline {
                Text(AppLanguage.text("The line is your 7-day baseline. Dots are single weigh-ins; day-to-day swings are normal."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func statsGrid(_ period: BodyWeightTrend.Period) -> some View {
        let dateStyle = Date.FormatStyle.dateTime.month(.abbreviated).day().locale(AppLanguage.locale)
        let consistency = Int((Double(period.days.count) / Double(period.spanDays) * 100).rounded())
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                statTile(AppLanguage.text("Average"), unit.bodyWeight(period.averageLb), note: nil)
                statTile(AppLanguage.text("Weigh-ins"),
                         String(format: AppLanguage.text("%d of %d days"), period.days.count, period.spanDays),
                         note: String(format: AppLanguage.text("%d%% of days"), min(100, consistency)))
            }
            GridRow {
                statTile(AppLanguage.text("Lowest"), unit.bodyWeight(period.lowest.weightLb), note: period.lowest.date.formatted(dateStyle))
                statTile(AppLanguage.text("Highest"), unit.bodyWeight(period.highest.weightLb), note: period.highest.date.formatted(dateStyle))
            }
        }
        .padding(.vertical, 6)
    }

    private func statTile(_ title: String, _ value: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Text(note ?? " ").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: Theme.controlSurface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Latest weigh-in against roughly 7, 30, 90 and 365 days ago, and the very first.
    @ViewBuilder private func changesSection(_ trend: BodyWeightTrend) -> some View {
        let spans: [(Int, String)] = [(7, "7 days"), (30, "30 days"), (90, "90 days"), (365, "1 year")]
        let rows = spans.compactMap { span, label in trend.change(overDays: span).map { (AppLanguage.text(label), $0) } }
        if trend.days.count >= 2 {
            Section {
                ForEach(rows, id: \.0) { label, change in
                    changeRow(label, change: change)
                }
                if let first = trend.days.first, let last = trend.days.last {
                    changeRow(AppLanguage.text("Since first weigh-in"), change: last.weightLb - first.weightLb,
                              note: first.date.formatted(Date.FormatStyle.dateTime.month(.abbreviated).day().year().locale(AppLanguage.locale)))
                }
            } header: {
                Text(AppLanguage.text("Changes"))
            } footer: {
                Text(AppLanguage.text("Your latest weigh-in compared with the closest one to each point."))
            }
        }
    }

    private func changeRow(_ label: String, change: Double, note: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(unit.bodyWeightChange(change)).fontWeight(.semibold).monospacedDigit().foregroundStyle(changeColor(change))
        }
        .accessibilityElement(children: .combine)
    }

    /// "At this pace, you'll reach it around Jan 12" from the last month's weekly rate.
    private func goalPace(_ goal: BodyWeightGoal, trend: BodyWeightTrend, currentLb: Double) -> String? {
        guard !goal.reached(currentLb: currentLb),
              let rate = (trend.period(lastDays: 30)?.weeklyRateLb ?? trend.period(lastDays: 90)?.weeklyRateLb) else { return nil }
        if let date = goal.estimatedDate(currentLb: currentLb, weeklyRateLb: rate) {
            let day = date.formatted(Date.FormatStyle.dateTime.month(.abbreviated).day().year().locale(AppLanguage.locale))
            return String(format: AppLanguage.text("At this pace, around %@"), day)
        }
        return goal.isToward(changeLb: rate) ? nil : AppLanguage.text("Recent trend is heading away from your goal")
    }

    @MainActor private func load() async {
        do {
            let result: BodyWeightProgress = try await store.featureQuery("home:weightProgress", args: ["limit": 180])
            entries = result.entries
            goal = BodyWeightGoal.load(account: store.accountCacheKey)
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
        loading = false
    }
    private func saveGoal(startLb: Double?) {
        guard let startLb, let target = BodyWeightEntrySheet.pounds(from: goalText, unit: unit) else {
            error = AppLanguage.text("Enter a valid weight greater than zero and no more than 1,400 lb.")
            return
        }
        // Editing the target keeps the original starting point.
        setGoal(BodyWeightGoal(targetLb: target, startLb: goal?.startLb ?? startLb))
    }
    private func setGoal(_ newGoal: BodyWeightGoal?) {
        BodyWeightGoal.save(newGoal, account: store.accountCacheKey)
        goal = newGoal
    }
    private func delete(_ entry: BodyWeightEntry) {
        Task { @MainActor in
            do {
                let _: BodyWeightDeleted = try await store.featureMutation("home:deleteWeightEntry", args: ["entryId": entry.id])
                await load()
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct BodyWeightSaved: Decodable { let weightLb: Double }
private struct BodyWeightDeleted: Decodable { let ok: Bool }

/// The weigh-in form, shared by the tracker and Home's "Log today" button.
/// It opens on the last weigh-in: scroll the ruler a little, then save.
struct BodyWeightEntrySheet: View {
    let store: GymStore
    var lastWeightLb: Double?
    var onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double
    @State private var date = Date()
    @State private var saving = false
    @State private var entryError: String?
    @State private var typing = false
    @State private var typed = ""
    private let unit = WeightUnit.current
    private let range: ClosedRange<Double>

    init(store: GymStore, lastWeightLb: Double? = nil, onSaved: @escaping () -> Void) {
        self.store = store
        self.lastWeightLb = lastWeightLb
        self.onSaved = onSaved
        let unit = WeightUnit.current
        let range: ClosedRange<Double> = unit == .pounds ? 40...1400 : 20...635
        self.range = range
        let start = lastWeightLb.map { unit.display(pounds: $0) } ?? (unit == .pounds ? 160 : 70)
        _value = State(initialValue: min(range.upperBound, max(range.lowerBound, (start * 10).rounded() / 10)))
    }

    /// Typed text in `unit` to pounds, or nil when the server wouldn't accept it.
    static func pounds(from text: String, unit: WeightUnit) -> Double? {
        let number = NumberFormatter()
        number.numberStyle = .decimal
        guard let value = number.number(from: text.trimmingCharacters(in: .whitespaces))?.doubleValue, value > 0, value.isFinite,
              unit.pounds(fromDisplayed: value) <= 1400 else { return nil }
        return unit.pounds(fromDisplayed: value)
    }

    /// How the ruler's value compares with the last weigh-in.
    private var caption: String {
        guard let lastWeightLb else { return AppLanguage.text("Scroll the ruler to your weight") }
        let last = (unit.display(pounds: lastWeightLb) * 10).rounded() / 10
        let change = value - last
        guard abs(change) >= 0.05 else { return AppLanguage.text("Same as your last weigh-in") }
        return String(format: AppLanguage.text("%@ %.1f %@ from your last weigh-in"), change < 0 ? "↓" : "↑", abs(change), unit.rawValue)
    }

    private func nudge(_ symbol: String, _ change: Double, label: String) -> some View {
        Button {
            value = min(range.upperBound, max(range.lowerBound, ((value + change) * 10).rounded() / 10))
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).frame(width: 40, height: 40)
                .background(Color(uiColor: Theme.controlSurface), in: Circle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(AppLanguage.text(label))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 18) {
                    nudge("minus", -0.1, label: "Decrease weight")
                    Button { typed = ""; typing = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(String(format: "%.1f", value)).font(.system(size: 52, weight: .bold, design: .rounded))
                                .monospacedDigit().contentTransition(.numericText(value: value))
                            Text(unit.rawValue).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                        }.frame(minWidth: 190)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(AppLanguage.text("Type weight"))
                    nudge("plus", 0.1, label: "Increase weight")
                }
                .animation(.snappy(duration: 0.2), value: value)
                Text(caption).font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
                BodyWeightDial(value: $value, range: range).frame(height: 62).padding(.top, 22)
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    .padding(.horizontal, 20).padding(.top, 18)
                if let entryError { Text(entryError).font(.footnote).foregroundStyle(.red).padding(.horizontal, 20).padding(.top, 8) }
                Spacer(minLength: 12)
                Button { save() } label: {
                    Text(saving ? AppLanguage.text("Saving…") : String(format: AppLanguage.text("Save %@"), String(format: "%.1f %@", value, unit.rawValue)))
                        .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent).disabled(saving)
                .padding(.horizontal, 20).padding(.bottom, 12)
            }
            .padding(.top, 8)
            .navigationTitle("Log weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("Type weight", isPresented: $typing) {
                TextField(unit.rawValue, text: $typed).keyboardType(.decimalPad)
                Button("OK") {
                    if let pounds = Self.pounds(from: typed, unit: unit) {
                        value = min(range.upperBound, max(range.lowerBound, (unit.display(pounds: pounds) * 10).rounded() / 10))
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func save() {
        saving = true
        entryError = nil
        Task { @MainActor in
            defer { saving = false }
            do {
                let _: BodyWeightSaved = try await store.featureMutation("home:addWeightEntry", args: ["weightLb": unit.pounds(fromDisplayed: value), "recordedAt": date.timeIntervalSince1970 * 1000])
                onSaved()
                dismiss()
            } catch { self.entryError = error.localizedDescription }
        }
    }
}

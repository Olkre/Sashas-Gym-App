import SwiftUI

struct TrainingSetupSnapshot: Decodable {
    let pending: Bool
    let answers: [String: String]
}

struct TrainingSetupView: View {
    private enum Step: Int, CaseIterable {
        case goal, experience, schedule, equipment

        var title: String {
            switch self {
            case .goal: "What’s your training goal?"
            case .experience: "How long have you trained?"
            case .schedule: "How often can you train?"
            case .equipment: "What equipment can you use?"
            }
        }

        var detail: String {
            switch self {
            case .goal: "Pick the goal that matters most."
            case .experience: "Coach uses this to set difficulty."
            case .schedule: "Choose how many days per week you can train."
            case .equipment: "Select all that apply."
            }
        }

        var symbol: String {
            switch self {
            case .goal: "target"
            case .experience: "chart.bar.xaxis"
            case .schedule: "calendar"
            case .equipment: "dumbbell.fill"
            }
        }
    }

    let store: GymStore
    let automatic: Bool
    let initialSnapshot: TrainingSetupSnapshot?
    let onClose: (Bool) -> Void

    @State private var goal = ""
    @State private var experience = ""
    @State private var days = ""
    @State private var equipment = ""
    @State private var favorites = ""
    @State private var weight = ""
    @State private var height = ""
    @State private var loaded = false
    @State private var unavailable = false
    @State private var busy = false
    @State private var saved = false
    @State private var problem: String?
    @State private var skipFailed = false
    @State private var step: Step?
    @State private var usesCustomGoal = false
    @State private var equipmentChoices: Set<String> = []
    @AccessibilityFocusState private var headingFocused: Bool
    @FocusState private var equipmentFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let unit = WeightUnit.current
    /// Units follow the app-wide settings in Profile → Preferences.
    private let selectedHeightUnit = HeightUnit.current
    /// Latest entry in the Body weight tracker, which is the one place body weight lives.
    @State private var loggedWeightLb: Double?
    private let goals = ["Get stronger", "Build muscle", "Train consistently"]
    private let experiences = ["New to training", "Less than a year", "1–3 years", "More than 3 years"]
    private let equipmentOptions = ["Dumbbells", "Barbell and rack", "Machines or cables", "No equipment"]
    private var heightUnit: String { selectedHeightUnit.rawValue }

    var body: some View {
        NavigationStack {
            Group {
                if saved {
                    planOffer
                } else if loaded {
                    if automatic { onboarding }
                    else { questions }
                } else if unavailable {
                    ContentUnavailableView {
                        Label(text("Training setup unavailable"), systemImage: "person.crop.circle")
                    } description: {
                        Text(text("Sign in with a personal account to set up Coach."))
                    }
                } else if let problem {
                    ContentUnavailableView {
                        Label(text("Couldn’t load training setup"), systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(problem)
                    } actions: {
                        Button(text("Retry")) { Task { await load() } }
                            .disabled(busy)
                    }
                } else {
                    ProgressView(text("Loading…"))
                }
            }
            .navigationTitle(text(saved ? "Starter plan" : "Training setup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if automatic, !saved, let step {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            navigate(to: Step(rawValue: step.rawValue - 1))
                        } label: {
                            Label(text("Back"), systemImage: "chevron.backward")
                                .labelStyle(.iconOnly)
                        }
                        .disabled(busy)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(text("Skip")) { advance(from: step, skipping: true) }
                            .disabled(busy)
                    }
                } else if !automatic {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(text(saved ? "Done" : "Cancel")) { onClose(false) }
                            .disabled(busy)
                    }
                }
            }
        }
        .tint(Color(uiColor: Theme.accent))
        .alert(text("Couldn’t skip training setup"), isPresented: $skipFailed) {
            Button(text("Continue for now")) { onClose(false) }
            Button(text("Cancel"), role: .cancel) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
        .task {
            guard !loaded else { return }
            if let initialSnapshot { fill(initialSnapshot) }
            else { await load() }
        }
    }

    private var onboarding: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let step {
                        stepProgress(step)
                        screenHeading(step.title, detail: step.detail)
                        illustration(step.symbol, step: step)
                        if step == .equipment {
                            Spacer(minLength: 0)
                        }
                        stepOptions(step)
                    } else {
                        illustration("figure.strengthtraining.traditional")
                        screenHeading("How do you want to start?",
                                      detail: "Coach can suggest a first workout and a week of training.")
                        Text(text("Your answers are optional and saved as private Coach notes."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
            }
            .id(step)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color(uiColor: Theme.pageBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(.red)
                }
                if let step {
                    primaryButton(step == .equipment ? "Save and continue" : "Continue") {
                        advance(from: step)
                    }
                    .disabled(busy || !hasAnswer(for: step))
                } else {
                    primaryButton("Go to Home") { Task { await skip() } }
                        .disabled(busy)
                    Button(text("Set up a starter plan")) { navigate(to: .goal) }
                        .controlSize(.large)
                        .disabled(busy)
                }
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: Theme.pageBackground))
        }
    }

    private func illustration(_ symbol: String, step: Step? = nil) -> some View {
        let accent = Color(uiColor: Theme.accent)
        let count = Int(days) ?? 0
        return HStack(spacing: 20) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(accent)
            if step == .schedule {
                HStack(spacing: 5) {
                    ForEach(1...7, id: \.self) { index in
                        Capsule()
                            .fill(index <= count ? accent : accent.opacity(0.15))
                            .frame(maxWidth: 20)
                            .frame(height: 22)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: count)
            } else if step == .equipment {
                ForEach(equipmentOptions, id: \.self) { option in
                    Image(systemName: equipmentSymbol(option))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(accent)
                        .opacity(equipmentChoices.contains(option) ? 1 : 0.25)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: step == nil ? 124 : 66)
        .background(accent.opacity(0.1), in: .rect(cornerRadius: 20))
        .accessibilityHidden(true)
    }

    private func equipmentSymbol(_ option: String) -> String {
        switch option {
        case "Dumbbells": "dumbbell"
        case "Barbell and rack": "figure.strengthtraining.traditional"
        case "Machines or cables": "figure.rower"
        default: "figure.strengthtraining.functional"
        }
    }

    private func screenHeading(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text(title))
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
            Text(text(detail)).foregroundStyle(.secondary)
        }
    }

    private func stepProgress(_ step: Step) -> some View {
        let count = Step.allCases.count
        let label = String(format: text("Step %1$d of %2$d"), step.rawValue + 1, count)
        return VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                ForEach(Step.allCases, id: \.rawValue) { segment in
                    Capsule()
                        .fill(segment.rawValue <= step.rawValue ? Color(uiColor: Theme.accent) : Color.secondary.opacity(0.22))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func stepOptions(_ step: Step) -> some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 6) { optionsContent(step) }
        } else {
            optionsContent(step)
        }
    }

    private func optionsContent(_ step: Step) -> some View {
        VStack(spacing: 8) {
            switch step {
            case .goal:
                ForEach(goals, id: \.self) { option in
                    let symbol = switch option {
                    case "Get stronger": "dumbbell"
                    case "Build muscle": "figure.strengthtraining.traditional"
                    default: "calendar.badge.checkmark"
                    }
                    choice(option, symbol: symbol, selected: !usesCustomGoal && goal == option) {
                        usesCustomGoal = false
                        goal = option
                    }
                }
                choice("Something else", symbol: "square.and.pencil", selected: usesCustomGoal) {
                    if !usesCustomGoal { goal = "" }
                    usesCustomGoal = true
                }
                if usesCustomGoal {
                    TextField(text("Training goal"), text: $goal, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.sentences)
                }
            case .experience:
                ForEach(experiences, id: \.self) { option in
                    choice(option, selected: experience == option) { experience = option }
                }
            case .schedule:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                    ForEach(1...7, id: \.self) { day in
                        let option = String(day)
                        choice(option, selected: days == option, compact: true) { days = option }
                    }
                }
            case .equipment:
                ForEach(equipmentOptions, id: \.self) { option in
                    choice(option, symbol: equipmentSymbol(option), selected: equipmentChoices.contains(option)) {
                        toggleEquipment(option)
                    }
                }
                otherEquipmentField
            }
        }
        .disabled(busy)
    }

    private var otherEquipmentField: some View {
        let accent = Color(uiColor: Theme.accent)
        let outline = RoundedRectangle(cornerRadius: 16)
        return HStack(spacing: 10) {
            Image(systemName: "square.and.pencil")
                .foregroundStyle(equipmentFieldFocused ? accent : Color.secondary)
                .accessibilityHidden(true)
            TextField(text("Other equipment"), text: $equipment, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...3)
                .textInputAutocapitalization(.sentences)
                .focused($equipmentFieldFocused)
                .onChange(of: equipment) { _, value in
                    if !trim(value).isEmpty { equipmentChoices.remove("No equipment") }
                }
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 50)
        .background(.thinMaterial, in: outline)
        .overlay {
            outline.strokeBorder(equipmentFieldFocused ? accent : Color.secondary.opacity(0.22))
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
    }

    private func choice(_ title: String, symbol: String? = nil, selected: Bool, compact: Bool = false, action: @escaping () -> Void) -> some View {
        let accent = Color(uiColor: Theme.accent)
        return Button(action: action) {
            HStack {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.body.weight(.medium))
                        .foregroundStyle(selected ? accent : Color.secondary)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                }
                Text(text(title)).frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                if !compact {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? accent : Color.secondary.opacity(0.45))
                        .accessibilityHidden(true)
                }
            }
            .font(.body.weight(selected ? .semibold : .regular))
            .padding(.horizontal, compact ? 4 : 12)
            .padding(.vertical, 10)
            .frame(minHeight: compact ? 44 : 48)
            .modifier(ChoiceSurface(tint: selected ? accent : nil, interactive: !reduceMotion))
        }
        .buttonStyle(ChoicePressStyle(reduceMotion: reduceMotion))
        .sensoryFeedback(.selection, trigger: selected) { _, isSelected in isSelected }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private struct ChoiceSurface: ViewModifier {
        let tint: Color?
        let interactive: Bool
        private let shape = RoundedRectangle(cornerRadius: 16)

        func body(content: Content) -> some View {
            if #available(iOS 26, *) {
                content
                    .glassEffect(.regular.tint(tint?.opacity(0.23)).interactive(interactive), in: shape)
                    .contentShape(shape)
            } else {
                content
                    .background(tint?.opacity(0.12) ?? .clear, in: shape)
                    .background(.regularMaterial, in: shape)
                    .overlay { shape.strokeBorder(tint ?? Color.secondary.opacity(0.2)) }
                    .contentShape(shape)
            }
        }
    }

    private struct ChoicePressStyle: ButtonStyle {
        let reduceMotion: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text(title))
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    if busy, step == .equipment { ProgressView().accessibilityHidden(true) }
                }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private var onboardingEquipment: String {
        (equipmentOptions.filter { equipmentChoices.contains($0) } + [trim(equipment)])
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private func toggleEquipment(_ option: String) {
        if equipmentChoices.remove(option) != nil { return }
        if option == "No equipment" {
            equipmentChoices = [option]
            equipment = ""
        } else {
            equipmentChoices.remove("No equipment")
            equipmentChoices.insert(option)
        }
    }

    private func navigate(to next: Step?) {
        problem = nil
        step = next
        Task { @MainActor in
            await Task.yield()
            headingFocused = true
        }
    }

    private func hasAnswer(for step: Step) -> Bool {
        switch step {
        case .goal: !trim(goal).isEmpty
        case .experience: !experience.isEmpty
        case .schedule: !days.isEmpty
        case .equipment: !onboardingEquipment.isEmpty
        }
    }

    private func advance(from step: Step, skipping: Bool = false) {
        guard !busy else { return }
        if skipping {
            switch step {
            case .goal:
                goal = ""
                usesCustomGoal = false
            case .experience: experience = ""
            case .schedule: days = ""
            case .equipment:
                equipment = ""
                equipmentChoices.removeAll()
            }
        }
        let answer = step == .goal ? trim(goal) : step == .equipment ? onboardingEquipment : ""
        guard answer.utf16.count <= 200 else {
            problem = text("Keep each answer to 200 characters or fewer.")
            return
        }
        if let next = Step(rawValue: step.rawValue + 1) {
            navigate(to: next)
        } else {
            Task {
                if Step.allCases.contains(where: hasAnswer) { await save() }
                else { await skip() }
            }
        }
    }

    private var questions: some View {
        Form {
            Section {
                textField("Training goal", hint: "e.g. Get stronger", value: $goal)
                Picker(text("Training experience"), selection: $experience) {
                    Text(text("Choose")).tag("")
                    ForEach(experiences, id: \.self) { Text(text($0)).tag($0) }
                }
                Picker(text("Training days per week"), selection: $days) {
                    Text(text("Choose")).tag("")
                    ForEach(1...7, id: \.self) { Text(String($0)).tag(String($0)) }
                }
            } header: {
                Text(text("Your training"))
            } footer: {
                Text(text("Answer what you’d like to share. Coach will use these private notes across chats. You can edit or delete them in Profile → Training → Coach memory."))
            }

            Section(text("Equipment and exercises")) {
                textField("Available equipment", hint: "e.g. Dumbbells and a bench", value: $equipment)
                textField("Favorite exercises", hint: "e.g. Squats and rows", value: $favorites)
            }

            Section {
                numericField("Body weight", unit: unit.rawValue, value: $weight)
                numericField("Height", unit: heightUnit, value: $height)
            } header: {
                Text(text("About you"))
            } footer: {
                Text(text("Body weight is shared with your Body weight tracker. A new weight is logged there for today. Units follow Profile → Preferences."))
            }

            Section {
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(.red)
                }
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text(text("Save and continue"))
                            .fontWeight(.semibold)
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy || ![goal, experience, days, equipment, favorites, weight, height].contains { !trim($0).isEmpty })
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var planOffer: some View {
        let accent = Color(uiColor: Theme.accent)
        return GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "list.clipboard")
                        .font(.system(size: 38, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(accent)
                        .frame(width: 88, height: 88)
                        .background(accent.opacity(0.12), in: .rect(cornerRadius: 26))
                        .accessibilityHidden(true)

                    VStack(spacing: 10) {
                        Text(text(automatic ? "Ready for your first workout?" : "Ready for your first plan?"))
                            .font(.largeTitle.bold())
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 290)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($headingFocused)
                        Text(text("Coach can suggest a week of training and what to do in your first workout, using the details you shared."))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .center)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                primaryButton("Ask Coach for a plan") { onClose(true) }
                    .fontWeight(.semibold)
                if automatic {
                    Button {
                        onClose(false)
                    } label: {
                        Text(text("Go to Home"))
                            .fontWeight(.medium)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: Theme.pageBackground))
        }
        .background(Color(uiColor: Theme.pageBackground))
    }

    private func textField(_ title: String, hint: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text(title)).font(.subheadline)
            TextField(text(hint), text: value, axis: .vertical)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel(text(title))
        }
    }

    private func numericField(_ title: String, unit: String, value: Binding<String>) -> some View {
        HStack {
            Text(text(title))
            Spacer()
            TextField(text("Optional"), text: value)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("\(text(title)), \(unit)")
            Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    private func fill(_ snapshot: TrainingSetupSnapshot) {
        let answers = snapshot.answers
        goal = answers["goal"] ?? ""
        experience = answers["experience"] ?? ""
        days = answers["days"] ?? ""
        equipment = answers["equipment"] ?? ""
        if automatic {
            usesCustomGoal = !goal.isEmpty && !goals.contains(goal)
            let items = equipment.components(separatedBy: ", ").filter { !$0.isEmpty }
            equipmentChoices = Set(items.filter { equipmentOptions.contains($0) })
            equipment = items.filter { !equipmentOptions.contains($0) }.joined(separator: ", ")
        }
        favorites = answers["favorites"] ?? ""
        if let pounds = loggedWeightLb ?? answers["weightLb"].flatMap(Double.init) {
            weight = display(unit.display(pounds: pounds))
        }
        if let raw = answers["heightCm"], let centimeters = Double(raw) {
            height = display(selectedHeightUnit.display(centimeters: centimeters))
        }
        loaded = true
    }

    private func load() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let snapshot: TrainingSetupSnapshot? = try await store.featureQuery("coachMemory:trainingSetup")
            if let snapshot {
                if let progress: TrainingSetupWeightProgress = try? await store.featureQuery("home:weightProgress", args: ["limit": 1]) {
                    loggedWeightLb = progress.latestWeightLb
                }
                fill(snapshot)
            }
            else { unavailable = true }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func skip() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let _: Bool = try await store.featureMutation("coachMemory:skipTrainingSetup", args: [:])
            onClose(false)
        } catch {
            problem = error.localizedDescription
            skipFailed = true
        }
    }

    private func save() async {
        guard !busy else { return }
        problem = nil
        let values = ["goal": goal, "experience": experience, "days": days,
                      "equipment": automatic ? onboardingEquipment : equipment, "favorites": favorites]
        var answers = values.mapValues(trim).filter { !$0.value.isEmpty }
        guard answers.values.allSatisfy({ $0.utf16.count <= 200 }) else {
            problem = text("Keep each answer to 200 characters or fewer.")
            return
        }
        var newWeighInLb: Double?
        if !trim(weight).isEmpty {
            guard let value = decimal(weight), (0.1...1400).contains(unit.pounds(fromDisplayed: value)) else {
                problem = text("Enter a valid body weight.")
                return
            }
            let pounds = unit.pounds(fromDisplayed: value)
            answers["weightLb"] = wireNumber(pounds)
            // The field shows the latest weigh-in; log a new one only when the user changed it.
            let shown = loggedWeightLb.map { unit.display(pounds: $0) }
            if shown.map({ abs($0 - value) >= 0.05 }) ?? true { newWeighInLb = pounds }
        }
        if !trim(height).isEmpty {
            guard let value = decimal(height), (0.1...300).contains(selectedHeightUnit.centimeters(fromDisplayed: value)) else {
                problem = text("Enter a valid height.")
                return
            }
            answers["heightCm"] = wireNumber(selectedHeightUnit.centimeters(fromDisplayed: value))
        }

        busy = true
        defer { busy = false }
        do {
            if let newWeighInLb {
                let _: TrainingSetupWeighIn = try await store.featureMutation("home:addWeightEntry", args: ["weightLb": newWeighInLb])
                loggedWeightLb = newWeighInLb
            }
            let _: Bool = try await store.featureMutation("coachMemory:saveTrainingSetup", args: ["answers": answers])
            saved = true
        } catch {
            problem = error.localizedDescription
        }
    }

    private func text(_ key: String) -> String { AppLanguage.text(key) }
    private func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func display(_ value: Double) -> String {
        value.formatted(.number.locale(AppLanguage.locale).grouping(.never).precision(.fractionLength(0...2)))
    }
    private func decimal(_ value: String) -> Double? {
        let normalized = trim(value).replacingOccurrences(of: AppLanguage.locale.decimalSeparator ?? ".", with: ".")
        guard normalized.range(of: #"^[0-9]+([.][0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
        return Double(normalized)
    }
    private func wireNumber(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private struct TrainingSetupWeightProgress: Decodable { let latestWeightLb: Double? }
private struct TrainingSetupWeighIn: Decodable { let weightLb: Double }

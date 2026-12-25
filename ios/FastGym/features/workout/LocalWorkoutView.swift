import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LocalWorkoutViewController: UIHostingController<LocalWorkoutView> {
    static var opensOnLaunch: Bool {
        get { UserDefaults.standard.bool(forKey: "FastGym.opensLocalWorkoutLog") }
        set { UserDefaults.standard.set(newValue, forKey: "FastGym.opensLocalWorkoutLog") }
    }

    init() {
        super.init(rootView: LocalWorkoutView(log: .shared))
        navigationItem.title = AppLanguage.text("Local workout log")
    }

    @MainActor @preconcurrency required dynamic init?(coder: NSCoder) { nil }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil { Self.opensOnLaunch = false }
    }
}

struct LocalWorkoutView: View {
    @ObservedObject var log: LocalWorkoutLog
    @State private var exercise = ""
    @State private var reps = ""
    @State private var weight = ""
    @State private var error: String?
    @State private var exportDocument: LocalWorkoutExportDocument?
    @State private var showingExporter = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case exercise, reps, weight }
    private let suggestions = ["Bench press", "Deadlift", "Dumbbell row", "Overhead press", "Pull-up", "Squat"]

    var body: some View {
        Form {
            if let state = log.state {
                Section {
                    Picker(AppLanguage.text("Weight unit"), selection: Binding(
                        get: { state.unit },
                        set: { unit in
                            if save({ try log.setUnit(unit) }) { weight = "" }
                        }
                    )) {
                        Text("lb").tag(WeightUnit.pounds)
                        Text("kg").tag(WeightUnit.kilograms)
                    }
                } footer: {
                    Text(AppLanguage.text("Workouts are saved only on this device."))
                }

                Section(AppLanguage.text("Workout")) {
                    if let workout = state.active {
                        setEditor(state)
                        ForEach(workout.sets) { set in
                            setRow(set, unit: state.unit)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        save { try log.removeSet(set.id) }
                                    } label: {
                                        Label(AppLanguage.text("Delete"), systemImage: "trash")
                                    }
                                }
                        }
                        if workout.sets.isEmpty {
                            Button(AppLanguage.text("Cancel empty workout"), role: .cancel) {
                                save { try log.cancelEmptyWorkout() }
                            }
                        } else {
                            Button(AppLanguage.text("Finish workout")) {
                                if save({ try log.finish() }) {
                                    exercise = ""
                                    reps = ""
                                    weight = ""
                                    focusedField = nil
                                }
                            }
                            .accessibilityIdentifier("localWorkouts.finish")
                        }
                    } else {
                        Button(AppLanguage.text("Start workout")) { save { try log.start() } }
                            .accessibilityIdentifier("localWorkouts.start")
                    }
                }

                Section(AppLanguage.text("History")) {
                    Menu {
                        Button("CSV") { export(as: .commaSeparatedText) }
                        Button("JSON") { export(as: .json) }
                    } label: {
                        Label(AppLanguage.text("Export data"), systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("localWorkouts.export")
                    .disabled(state.history.isEmpty)
                    if state.history.isEmpty {
                        Text(AppLanguage.text("No completed workouts yet."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(state.history) { workout in
                        DisclosureGroup {
                            ForEach(workout.sets) { setRow($0, unit: state.unit) }
                        } label: {
                            Text(workout.startedAt, format: .dateTime.day().month().year().hour().minute())
                        }
                        .accessibilityIdentifier("localWorkouts.historyItem")
                    }
                }
            } else {
                Section {
                    Text(AppLanguage.text("Couldn’t read your saved workouts."))
                    Button(AppLanguage.text("Retry")) { save { try log.reload() } }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: exportDocument?.type ?? .json,
            defaultFilename: "sgym-local-workouts-\(Date().formatted(.iso8601.year().month().day()))"
        ) { result in
            exportDocument = nil
            if case .failure = result {
                error = AppLanguage.text("Couldn’t export your local workouts. Try again.")
            }
        }
        .alert(AppLanguage.text("Local workout log"), isPresented: Binding(
            get: { error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button(AppLanguage.text("OK"), role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func export(as type: UTType) {
        let sessions = log.completedExportSessions()
        guard !sessions.isEmpty else { return }
        do {
            let data = type == .json
                ? try WorkoutDataExport.json(sessions)
                : Data(WorkoutDataExport.csv(sessions).utf8)
            exportDocument = LocalWorkoutExportDocument(data: data, type: type)
            focusedField = nil
            showingExporter = true
        } catch {
            self.error = AppLanguage.text("Couldn’t export your local workouts. Try again.")
        }
    }

    @ViewBuilder
    private func setEditor(_ state: LocalWorkoutLog.State) -> some View {
        HStack {
            TextField(AppLanguage.text("Exercise"), text: $exercise)
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .exercise)
                .accessibilityIdentifier("localWorkouts.exercise")
            Menu {
                ForEach(Array(Set(suggestions + state.history.flatMap { $0.sets.map(\.exercise) })).sorted(), id: \.self) { name in
                    Button(name) {
                        exercise = name
                        focusedField = .reps
                    }
                }
            } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel(AppLanguage.text("Choose exercise"))
        }
        TextField(AppLanguage.text("Reps"), text: $reps)
            .keyboardType(.numberPad)
            .focused($focusedField, equals: .reps)
            .accessibilityIdentifier("localWorkouts.reps")
        TextField("\(AppLanguage.text("Weight")) (\(state.unit.rawValue))", text: $weight)
            .keyboardType(.decimalPad)
            .focused($focusedField, equals: .weight)
            .accessibilityIdentifier("localWorkouts.weight")
        Button(AppLanguage.text("Log set")) { addSet() }
            .accessibilityIdentifier("localWorkouts.logSet")
    }

    private func setRow(_ set: LocalWorkoutLog.LoggedSet, unit: WeightUnit) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(set.exercise)
            Text("\(set.reps) × \(Format.load(unit.display(pounds: set.weightLb))) \(unit.rawValue)")
                .foregroundStyle(.secondary)
        }
    }

    private func addSet() {
        let enteredWeight = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        let decimalSeparator = Locale.current.decimalSeparator ?? "."
        let value = Double(enteredWeight.replacingOccurrences(of: decimalSeparator, with: "."))
        guard let count = Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)),
              let load = enteredWeight.isEmpty ? 0 : value else {
            error = AppLanguage.text("Enter an exercise, at least one rep, and a valid weight.")
            return
        }
        if save({ try log.logSet(exercise: exercise, reps: count, weight: load) }) {
            reps = ""
            focusedField = nil
        }
    }

    @discardableResult
    private func save(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch LocalWorkoutLog.InputError.invalidSet {
            error = AppLanguage.text("Enter an exercise, at least one rep, and a valid weight.")
        } catch {
            self.error = AppLanguage.text("Couldn’t save your local workout. Try again.")
        }
        return false
    }
}

private struct LocalWorkoutExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .json]

    let data: Data
    let type: UTType

    init(data: Data, type: UTType) {
        self.data = data
        self.type = type
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.init(data: data, type: configuration.contentType)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

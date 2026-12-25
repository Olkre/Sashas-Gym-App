import UIKit

/// Draft rules shared by the UIKit steps. The controls stay mounted while the
/// user moves between steps; loading data never overwrites a field already edited.
struct ExerciseFormDraft: Equatable {
    var name: String
    var description = ""
    var type = "dumbbell"
    var icon = "dumbbell.fill"
    var iconDirty = false
    var selectedCategories: Set<String> = []
    var activations: [String: Int] = [:]
    var generateAfterSave = false

    var hasCustomIcon: Bool { icon != ExerciseFormOptions.defaultIcon(for: type) }
    var savedIcon: String? { hasCustomIcon ? icon : nil }
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func hasUnsavedEdits(comparedTo baseline: ExerciseFormDraft, descriptionEdited: Bool) -> Bool {
        if name != baseline.name || type != baseline.type || icon != baseline.icon { return true }
        if descriptionEdited && description != baseline.description { return true }
        if selectedCategories != baseline.selectedCategories || activations != baseline.activations { return true }
        return false
    }

    mutating func applyDescriptionSuggestion(_ value: String, requestedName: String, requestedType: String, manuallyEdited: Bool) -> Bool {
        guard !manuallyEdited, description.isEmpty, trimmedName == requestedName, type == requestedType,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        description = value
        return true
    }

    mutating func selectType(_ value: String) {
        let usesDefault = !hasCustomIcon
        type = value
        if usesDefault { icon = ExerciseFormOptions.defaultIcon(for: value); iconDirty = true }
    }
    mutating func selectIcon(_ value: String) {
        icon = value; iconDirty = true; generateAfterSave = false
    }
    mutating func toggle(_ category: MuscleCategory) {
        if selectedCategories.remove(category.id) != nil {
            for muscle in category.muscles { activations[muscle.id] = nil }
        } else {
            selectedCategories.insert(category.id)
            for muscle in category.muscles where activations[muscle.id] == nil { activations[muscle.id] = 80 }
        }
    }
    mutating func mergeSuggestedActivations(_ values: [String: Int], categories: [MuscleCategory], protectedIds: Set<String>) {
        activations = activations.filter { protectedIds.contains($0.key) }
        for (id, value) in values where !protectedIds.contains(id) { activations[id] = value }
        selectedCategories = Set(categories.filter { category in category.muscles.contains { activations[$0.id] != nil } }.map(\.id))
    }
    mutating func applyEstimate(_ values: [String: Int], categories: [MuscleCategory]) {
        let known = Set(categories.flatMap(\.muscles).map(\.id))
        activations = values.filter { known.contains($0.key) }.mapValues { min(100, max(0, $0)) }
        selectedCategories = Set(categories.filter { category in category.muscles.contains { activations[$0.id] != nil } }.map(\.id))
    }
    static func completions(for name: String, candidates: [String]) -> [String] {
        guard name.last?.isWhitespace == false else { return [] }
        let word = name.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        guard !word.isEmpty else { return [] }
        return Array(Set(candidates).filter {
            $0.localizedCaseInsensitiveContains(word) && $0.lowercased().hasPrefix(word.lowercased()) && $0.localizedCaseInsensitiveCompare(word) != .orderedSame
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(3))
    }
}

struct ExerciseFormIcon { var name: String; var label: String }

enum ExerciseFormOptions {
    static let types: [(value: String, label: String, icon: String, color: UIColor)] = [
        ("dumbbell", "Dumbbell", "dumbbell.fill", .systemRed),
        ("barbell", "Barbell", "ExerciseIcons/barbell", .systemIndigo),
        ("machine", "Machine", "ExerciseIcons/machine", .systemOrange),
        ("cable", "Cable", "ExerciseIcons/cable", .systemPurple),
        ("smith", "Smith Machine", "ExerciseIcons/smithmachine", .systemTeal),
        ("calisthenics", "Calisthenics", "ExerciseIcons/bodyweight", .systemBlue),
        ("holds", "Holds", "ExerciseIcons/stretch", .systemMint),
        ("cardio", "Cardio", "figure.run", .systemPink),
        ("activity", "Activity", "ExerciseIcons/stretch", .systemGreen),
    ]
    static func defaultIcon(for type: String) -> String { types.first { $0.value == type }?.icon ?? "dumbbell.fill" }
    static let nameTerms = "Abdominal Abduction Adduction Back Barbell Bench Bicep Bodyweight Cable Calf Chest Curl Deadlift Decline Dip Dumbbell Extension Fly Front Glute Hamstring Hip Incline Kettlebell Lat Leg Lunge Machine Overhead Plank Preacher Press Pulldown Pull-up Push-up Raise Rear Romanian Row Seated Shoulder Smith Squat Standing Tricep".components(separatedBy: " ")
    static let icons: [ExerciseFormIcon] = [
        .init(name: "dumbbell.fill", label: "Dumbbell"),
        .init(name: "figure.run", label: "Running"),
        .init(name: "figure.walk", label: "Walking"),
        .init(name: "figure.hiking", label: "Hiking"),
        .init(name: "figure.outdoor.cycle", label: "Cycling"),
        .init(name: "figure.pool.swim", label: "Swimming"),
        .init(name: "figure.basketball", label: "Basketball"),
        .init(name: "figure.soccer", label: "Soccer"),
        .init(name: "figure.tennis", label: "Tennis"),
        .init(name: "figure.volleyball", label: "Volleyball"),
        .init(name: "figure.baseball", label: "Baseball"),
        .init(name: "figure.golf", label: "Golf"),
        .init(name: "figure.boxing", label: "Boxing"),
        .init(name: "figure.martial.arts", label: "Martial arts"),
        .init(name: "figure.jumprope", label: "Jump rope"),
        .init(name: "figure.yoga", label: "Yoga"),
        .init(name: "figure.dance", label: "Dance"),
        .init(name: "figure.climbing", label: "Climbing"),
        .init(name: "ExerciseIcons/absmachine", label: "Abs machine"),
        .init(name: "ExerciseIcons/barbell", label: "Barbell"),
        .init(name: "ExerciseIcons/barbellrow", label: "Barbell row"),
        .init(name: "ExerciseIcons/bench", label: "Bench"),
        .init(name: "ExerciseIcons/benchpress", label: "Bench press"),
        .init(name: "ExerciseIcons/bodyweight", label: "Bodyweight"),
        .init(name: "ExerciseIcons/bouldering", label: "Bouldering"),
        .init(name: "ExerciseIcons/calfextensionmachine", label: "Calf extension machine"),
        .init(name: "ExerciseIcons/cable", label: "Cable"),
        .init(name: "ExerciseIcons/cablelateralraise", label: "Cable lateral raise"),
        .init(name: "ExerciseIcons/cablerow", label: "Cable row"),
        .init(name: "ExerciseIcons/dipstation", label: "Dip station"),
        .init(name: "ExerciseIcons/facepull", label: "Face pull"),
        .init(name: "ExerciseIcons/forearmbarbellcurl", label: "Forearm barbell curl"),
        .init(name: "ExerciseIcons/glutelift", label: "Glute lift"),
        .init(name: "ExerciseIcons/hammercurl", label: "Hammer curl"),
        .init(name: "ExerciseIcons/hipabductionadduction", label: "Hip abduction/adduction"),
        .init(name: "ExerciseIcons/inclinedumbbellpress", label: "Incline dumbbell press"),
        .init(name: "ExerciseIcons/kettlebell", label: "Kettlebell"),
        .init(name: "ExerciseIcons/kneelingsinglecablelatpulldown", label: "Kneeling single-cable lat pulldown"),
        .init(name: "ExerciseIcons/latpulldown", label: "Lat pulldown"),
        .init(name: "ExerciseIcons/lateraldumbbellraise", label: "Lateral dumbbell raise"),
        .init(name: "ExerciseIcons/legcurl", label: "Leg curl"),
        .init(name: "ExerciseIcons/legextension", label: "Leg extension"),
        .init(name: "ExerciseIcons/legpress", label: "Leg press"),
        .init(name: "ExerciseIcons/machine", label: "Machine"),
        .init(name: "ExerciseIcons/overheadpress", label: "Overhead press"),
        .init(name: "ExerciseIcons/pecdeck", label: "Pec deck"),
        .init(name: "ExerciseIcons/pullupbar", label: "Pull-up bar"),
        .init(name: "ExerciseIcons/seatedoverheadshoulderpress", label: "Seated overhead shoulder press"),
        .init(name: "ExerciseIcons/singlearmdumbbellpreachercurl", label: "Single-arm dumbbell preacher curl"),
        .init(name: "ExerciseIcons/singlearmmtsrow", label: "Single-arm MTS row"),
        .init(name: "ExerciseIcons/smithmachine", label: "Smith machine"),
        .init(name: "ExerciseIcons/squat", label: "Squat"),
        .init(name: "ExerciseIcons/stretch", label: "Stretch"),
        .init(name: "ExerciseIcons/tricepoverheadextension", label: "Tricep overhead extension"),
    ]
}

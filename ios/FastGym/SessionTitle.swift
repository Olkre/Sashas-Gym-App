import Foundation

/// Short workout titles built from the muscles a session trained. Leg parts
/// become Legs, arm parts become Arms, and a session that mostly worked the
/// upper body says Upper Body instead of listing every part of it.
enum SessionTitle {
    /// A merged muscle bucket, in English; `displayName` translates it.
    enum Part: Equatable {
        case legs, arms, upperBody
        case muscle(String)

        var displayName: String {
            let ukrainian = AppLanguage.usesUkrainian
            switch self {
            case .legs: return ukrainian ? "Ноги" : "Legs"
            case .arms: return ukrainian ? "Руки" : "Arms"
            case .upperBody: return ukrainian ? "Верх тіла" : "Upper Body"
            case .muscle(let name): return AppLanguage.displayName(name, category: "muscle")
            }
        }

        var isUpperBody: Bool {
            switch self {
            case .arms, .upperBody: return true
            case .muscle(let name):
                return [.chest, .back, .shoulders].contains(MuscleGroup.forName(name))
            case .legs: return false
            }
        }
    }

    /// Upper-body parts it takes, in a session that also trained something
    /// else, to say Upper Body. Push or pull days (three upper parts and
    /// nothing else) keep their names.
    static let upperBodyMerge = 3

    /// The muscles, merged and deduplicated, in the order they were given
    /// (busiest first).
    static func parts(_ muscles: [String]) -> [Part] {
        var parts: [Part] = []
        for raw in muscles {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let part: Part
            switch MuscleGroup.forName(name) {
            case .upperLegs, .calves: part = .legs
            case .biceps, .triceps, .forearms: part = .arms
            case .chest: part = .muscle(MuscleGroup.chest.rawValue)
            case .back: part = .muscle(MuscleGroup.back.rawValue)
            case .shoulders: part = .muscle(MuscleGroup.shoulders.rawValue)
            case .core: part = .muscle(MuscleGroup.core.rawValue)
            case .other: part = .muscle(name)
            }
            if !parts.contains(part) { parts.append(part) }
        }
        let upper = parts.filter(\.isUpperBody)
        if upper.count >= upperBodyMerge, upper.count < parts.count || upper.count > upperBodyMerge,
           let first = parts.firstIndex(where: \.isUpperBody) {
            parts = parts.enumerated().compactMap { index, part in
                index == first ? .upperBody : (part.isUpperBody ? nil : part)
            }
        }
        return parts
    }

    /// "Legs & Upper Body", "Chest, Shoulders & Arms"; nil without muscles.
    static func text(muscles: [String]) -> String? {
        list(parts(muscles).map(\.displayName))
    }

    /// Joins names with commas and a final "&" ("і" in Ukrainian).
    static func list(_ names: [String]) -> String? {
        guard let last = names.last else { return nil }
        guard names.count > 1 else { return last }
        let and = AppLanguage.usesUkrainian ? "і" : "&"
        return names.dropLast().joined(separator: ", ") + " \(and) " + last
    }
}

import Foundation

enum ExerciseSort: String, CaseIterable {
    case recent
    case name
    case equipment
    case muscle
    case activation

    var title: String {
        switch self {
        case .recent: "Recent"
        case .name: "Name"
        case .equipment: "Equipment"
        case .muscle: "Muscle"
        case .activation: "Activation"
        }
    }
}

struct ExerciseQuery: Equatable {
    var text = ""
    var equipment: Set<String> = []
    var categories: Set<String> = []
    /// The muscle pill's group, matched like the catalog's section headers.
    var muscleGroup: MuscleGroup?
    var sort: ExerciseSort = .recent
    /// Lower rank is more recent. Missing ids have not been performed.
    var recent: [String: Int] = [:]
}

enum ExerciseSearch {
    static func rank(_ exercises: [CatalogExercise], query: ExerciseQuery) -> [CatalogExercise] {
        let terms = tokenize(query.text)
        let full = terms.joined(separator: " ")
        let candidates = exercises.compactMap { exercise -> Match? in
            guard !exercise.isArchived else { return nil }
            let inFilter = matchesFilter(exercise, query: query)
            if terms.isEmpty {
                return inFilter ? Match(exercise: exercise, inName: false, inFilter: true, score: 0) : nil
            }
            let match = Match(
                exercise: exercise,
                inName: nameMatches(exercise, terms: terms, full: full),
                inFilter: inFilter,
                score: score(exercise, terms: terms, full: full)
            )
            return match.score > 0 ? match : nil
        }

        // Every exercise stays listed; the recent sort only moves recently done ones to the front.
        return candidates.sorted { lhs, rhs in
            compare(lhs, rhs, query: query, searching: !terms.isEmpty)
        }.map(\.exercise)
    }

    static func matchesFilter(_ exercise: CatalogExercise, query: ExerciseQuery) -> Bool {
        (query.equipment.isEmpty || query.equipment.contains(exercise.exerciseType))
            && (query.categories.isEmpty || !Set(exercise.categories).isDisjoint(with: query.categories))
            && (query.muscleGroup == nil || MuscleGroup.of(exercise) == query.muscleGroup)
    }

    private struct Match {
        var exercise: CatalogExercise
        /// The name itself matched every search word, so it ranks above muscle and equipment hits.
        var inName: Bool
        var inFilter: Bool
        var score: Int
    }

    private static func compare(_ lhs: Match, _ rhs: Match, query: ExerciseQuery, searching: Bool) -> Bool {
        if searching, lhs.inFilter != rhs.inFilter { return lhs.inFilter }
        if searching, lhs.inName != rhs.inName { return lhs.inName }
        if searching, query.sort == .recent {
            // Recency only nudges name matches; muscle and equipment hits rank by how well they match.
            let boost = lhs.inName ? 18 : 0
            let left = lhs.score + (query.recent[lhs.exercise.id] == nil ? 0 : boost)
            let right = rhs.score + (query.recent[rhs.exercise.id] == nil ? 0 : boost)
            if left != right { return left > right }
        }
        let lhs = lhs.exercise
        let rhs = rhs.exercise
        switch query.sort {
        case .recent:
            let left = query.recent[lhs.id] ?? Int.max
            let right = query.recent[rhs.id] ?? Int.max
            if left != right { return left < right }
        case .name:
            break
        case .equipment:
            let order = lhs.equipmentTitle.localizedCaseInsensitiveCompare(rhs.equipmentTitle)
            if order != .orderedSame { return order == .orderedAscending }
        case .muscle:
            let order = lhs.primaryMuscle.localizedCaseInsensitiveCompare(rhs.primaryMuscle)
            if order != .orderedSame { return order == .orderedAscending }
        case .activation:
            if lhs.maxActivation != rhs.maxActivation { return lhs.maxActivation > rhs.maxActivation }
        }
        if lhs.name.count != rhs.name.count, searching, query.sort == .recent {
            return lhs.name.count < rhs.name.count
        }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    /// Every search word starts a word of the name, or is a typo of one; a hit
    /// inside a word ("rear" in "Forearm") is left to the muscle and equipment fields.
    /// Neighbouring name words also count joined, so "benchpress" matches "Bench Press".
    private static func nameMatches(_ exercise: CatalogExercise, terms: [String], full: String) -> Bool {
        [exercise.name, exercise.displayName].contains { name in
            let singles = tokenize(name)
            if singles.joined(separator: " ").hasPrefix(full) { return true }
            let words = singles + zip(singles, singles.dropFirst()).map { $0 + $1 }
            return terms.allSatisfy { term in
                ([term] + (expansions[term] ?? [])).contains { candidate in
                    words.contains { coverage(candidate, $0) > 0 }
                }
            }
        }
    }

    private static func score(_ exercise: CatalogExercise, terms: [String], full: String) -> Int {
        guard !terms.isEmpty else { return 1 }
        var total = 0
        let name = exercise.name.lowercased()
        if name == full { total += 160 }
        else if name.hasPrefix(full) { total += 80 }
        else if name.contains(full) { total += 30 }
        // A multi-word muscle like "rear delts" scores as a whole, weighted by how hard the exercise works it.
        if terms.count > 1 {
            var phrase = 0
            for activation in exercise.activations where phraseMatches(full, activation.muscleName) {
                phrase = max(phrase, 40 + Int((activation.percent / 2).rounded()))
            }
            for field in exercise.categories + [exercise.equipmentTitle] where phraseMatches(full, field) {
                phrase = max(phrase, 40)
            }
            total += phrase
        }
        for term in terms {
            let best = bestFieldScore(term, exercise: exercise)
            if best <= 0 { return 0 }
            total += best
        }
        return total
    }

    /// The whole query names this field, allowing a typo or two ("rear delt", "reer delts").
    private static func phraseMatches(_ full: String, _ field: String) -> Bool {
        let field = tokenize(field).joined(separator: " ")
        if field == full || field.hasPrefix(full) { return true }
        guard full.count >= 5 else { return false }
        let limit = full.count >= 9 ? 2 : 1
        return editDistance(full, field) <= limit
    }

    private static func bestFieldScore(_ term: String, exercise: CatalogExercise) -> Int {
        let candidates = [term] + (expansions[term] ?? [])
        var best = 0
        for candidate in candidates {
            best = max(best, fieldScore(candidate, field: exercise.name, bonus: 36))
            best = max(best, fieldScore(candidate, field: exercise.displayName, bonus: 36))
            best = max(best, fieldScore(candidate, field: exercise.equipmentTitle, bonus: 8))
            best = max(best, fieldScore(candidate, field: exercise.exerciseType, bonus: 8))
            for category in exercise.categories {
                best = max(best, fieldScore(candidate, field: category, bonus: 12))
            }
            for activation in exercise.activations {
                let bonus = 4 + Int((activation.percent / 5).rounded())
                best = max(best, fieldScore(candidate, field: activation.muscleName, bonus: bonus))
            }
        }
        return best
    }

    private static func fieldScore(_ term: String, field: String, bonus: Int) -> Int {
        let field = field.lowercased()
        guard !term.isEmpty, !field.isEmpty else { return 0 }
        if field == term { return 140 + bonus }
        if field.hasPrefix(term) { return 110 + bonus }
        let singles = field.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // Joined neighbours let "benchpress" (no space) and its typos match "Bench Press".
        let words = singles + zip(singles, singles.dropFirst()).map { $0 + $1 }
        if words.contains(where: { $0.hasPrefix(term) }) { return 96 + bonus }
        if term.count >= 3, field.contains(term) { return 72 + bonus }
        if term.count >= 3 {
            var best = 0
            for word in words {
                let covered = fuzzyCoverage(term, word)
                guard covered > 0 else { continue }
                let distance = editDistance(term, String(word.prefix(covered)))
                best = max(best, 48 + bonus - distance * 12)
            }
            if best > 0 { return best }
        }
        guard term.count >= 4 else { return 0 }
        let subsequence = subsequenceScore(term, field)
        return subsequence > 0 ? subsequence : 0
    }

    private static func subsequenceScore(_ term: String, _ field: String) -> Int {
        var index = field.startIndex
        var consecutive = 0
        var score = 0
        for character in term {
            guard let found = field[index...].firstIndex(of: character) else { return 0 }
            if field.distance(from: index, to: found) == 0 {
                consecutive += 1
                score += 6 + consecutive
            } else {
                consecutive = 0
                score += 1
            }
            index = field.index(after: found)
        }
        return score >= term.count * 4 ? min(36, score) : 0
    }

    /// Edit distance where swapping two neighbouring letters ("bnech") counts as one edit.
    private static func editDistance(_ a: String, _ b: String) -> Int {
        let left = Array(a)
        let right = Array(b)
        if abs(left.count - right.count) > 2 { return 3 }
        var before = [Int](repeating: 0, count: right.count + 1)
        var previous = Array(0...right.count)
        for (row, ca) in left.enumerated() {
            var current = [row + 1]
            for (column, cb) in right.enumerated() {
                let cost = ca == cb ? 0 : 1
                var value = min(current[column] + 1, previous[column + 1] + 1, previous[column] + cost)
                if row > 0, column > 0, ca == right[column - 1], left[row - 1] == cb {
                    value = min(value, before[column - 1] + 1)
                }
                current.append(value)
            }
            before = previous
            previous = current
        }
        return previous[right.count]
    }

    /// Parts of `name` the search text matched, for highlighting: each name
    /// word a search word (or synonym) starts, is a plural of ("Delt" for
    /// "delts"), or is a typo of. A word typed without its space
    /// ("benchpress") lights up both name words.
    static func highlightRanges(in name: String, query: String) -> [Range<String.Index>] {
        let terms = tokenize(query)
        guard !terms.isEmpty, !name.isEmpty else { return [] }
        let words = wordSpans(name)
        var found: [Range<String.Index>] = []
        for (position, word) in words.enumerated() {
            var best = 0
            for term in terms {
                for candidate in [term] + (expansions[term] ?? []) {
                    best = max(best, coverage(candidate, word.text))
                }
            }
            if best > 0 {
                found.append(word.range.lowerBound..<name.index(word.range.lowerBound, offsetBy: best))
            }
            guard position + 1 < words.count else { continue }
            let next = words[position + 1]
            let joined = word.text + next.text
            for term in terms where term.count > word.text.count {
                let covered = coverage(term, joined)
                // Reach at least two letters into the next word, so "delts" doesn't light up the F of "Delt Fly".
                guard covered >= word.text.count + 2 else { continue }
                found.append(word.range)
                found.append(next.range.lowerBound..<name.index(next.range.lowerBound, offsetBy: covered - word.text.count))
            }
        }
        var merged: [Range<String.Index>] = []
        for range in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// How many leading letters of `word` a search word covers: its prefix, the
    /// whole word for a plural ("delts" on "delt") or a typo ("benct" on "bench"), else 0.
    private static func coverage(_ candidate: String, _ word: String) -> Int {
        if word.hasPrefix(candidate) { return candidate.count }
        if word.count >= 3, candidate.hasPrefix(word), candidate.count - word.count <= 2 { return word.count }
        return fuzzyCoverage(candidate, word)
    }

    /// Three-letter typos stay close to a short word with the same initial,
    /// so "dis" finds "dips" without making short queries match everything.
    /// Longer queries also tolerate mistakes while a word is still being typed.
    private static func fuzzyCoverage(_ candidate: String, _ word: String) -> Int {
        guard candidate.count >= 3 else { return 0 }
        if candidate.count == 3 {
            guard (3...4).contains(word.count), candidate.first == word.first,
                  candidate.allSatisfy(\.isLetter), word.allSatisfy(\.isLetter) else { return 0 }
            return editDistance(candidate, word) <= 1 ? word.count : 0
        }
        let limit = candidate.count >= 7 ? 2 : 1
        if abs(word.count - candidate.count) <= limit, editDistance(candidate, word) <= limit { return word.count }
        // A typo in a word that is still being typed: "bencg" on "benchpress".
        if word.count > candidate.count, editDistance(candidate, String(word.prefix(candidate.count))) <= limit {
            return candidate.count
        }
        return 0
    }

    private static func wordSpans(_ name: String) -> [(text: String, range: Range<String.Index>)] {
        var spans: [(text: String, range: Range<String.Index>)] = []
        var index = name.startIndex
        while index < name.endIndex {
            guard name[index].isLetter || name[index].isNumber else {
                index = name.index(after: index)
                continue
            }
            var end = index
            while end < name.endIndex, name[end].isLetter || name[end].isNumber { end = name.index(after: end) }
            spans.append((name[index..<end].lowercased(), index..<end))
            index = end
        }
        return spans
    }

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static let expansions: [String: [String]] = [
        "pec": ["chest"],
        "pecs": ["chest"],
        "delt": ["delts", "shoulders"],
        "delts": ["shoulders"],
        "quad": ["quadriceps"],
        "quads": ["quadriceps", "legs"],
        "ham": ["hamstrings"],
        "hams": ["hamstrings"],
        "glute": ["glutes"],
        "lat": ["lats"],
        "lats": ["back"],
        "tri": ["triceps"],
        "bi": ["biceps"],
        "abs": ["core"],
        "legs": ["quadriceps", "hamstrings", "glutes", "calves"],
        "bb": ["barbell"],
        "db": ["dumbbell"],
        "bw": ["calisthenics", "bodyweight"],
        "bodyweight": ["calisthenics"],
        "deltoid": ["delts"],
        "deltoids": ["delts"],
        "shoulder": ["shoulders", "delts"],
        "posterior": ["rear"],
        "anterior": ["front"],
        "lateral": ["side"],
        "pectoral": ["chest"],
        "pectorals": ["chest"],
        "trap": ["traps"],
        "trapezius": ["traps"],
        "calf": ["calves"],
        "oblique": ["obliques"],
        "abdominals": ["abs", "core"],
        "lumbar": ["lower back"],
        "bicep": ["biceps"],
        "tricep": ["triceps"],
        "hamstring": ["hamstrings"],
        "forearm": ["forearms"],
        "dumbell": ["dumbbell"],
        "dumbells": ["dumbbell"],
        "dumbbells": ["dumbbell"],
        "barbells": ["barbell"],
        "machines": ["machine"],
        "cables": ["cable"],
    ]
}

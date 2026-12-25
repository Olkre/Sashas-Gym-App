import Foundation

enum ProfileSettingRow: Equatable {
    case ai, header, yearlyActivity, badges, bodyWeight, privacy, thousandClub, oneRepMax, formCheck, formRecordings, exercises, community, language, weightUnit, heightUnit, recentSearches, weeklyTargets, trainingSetup, coachMemory, activityColor, appIcon, anatomy, liveActivities, restReminder, streakReminder, weeklyTargetReminder, health, healthHistory, importData, exportData, advanced, policies, signIn, delete, displayName, profilePhoto, askCoach, settings
    case advancedDestination(ProfileAdvancedSettings.Destination)
    case gymCheckIn, theme

    /// The row's key in `SettingsRegistry.json`.
    var id: String {
        switch self {
        case .advancedDestination(let destination): "advanced.\(destination)"
        default: String(describing: self)
        }
    }

    /// Every row search can list, for turning registry ids back into rows.
    static let all: [ProfileSettingRow] = [
        .ai, .header, .yearlyActivity, .badges, .bodyWeight, .privacy, .thousandClub, .oneRepMax, .formCheck, .formRecordings,
        .exercises, .community, .language, .weightUnit, .heightUnit, .recentSearches, .weeklyTargets, .trainingSetup, .coachMemory, .activityColor,
        .appIcon, .anatomy, .liveActivities, .restReminder, .streakReminder, .weeklyTargetReminder, .health, .healthHistory,
        .importData, .exportData, .advanced, .policies, .signIn, .delete, .displayName, .profilePhoto, .askCoach, .settings,
        .gymCheckIn, .theme,
    ] + ProfileAdvancedSettings.Destination.allCases.map(ProfileSettingRow.advancedDestination)

    init?(id: String) {
        guard let row = Self.all.first(where: { $0.id == id }) else { return nil }
        self = row
    }

    private var entry: SettingsRegistry.Entry? { SettingsRegistry.shared.entry(id) }

    var title: String { entry?.title ?? id }

    var summary: String? { entry?.summary }

    fileprivate var keywords: String { entry?.searchText ?? "" }
}

enum ProfileSettingsSearch {
    private static let fillerWords: Set<String> = [
        "change", "set", "switch", "use", "turn", "enable", "disable", "find", "to", "my", "the", "please", "on", "off",
        "змінити", "увімкнути", "вимкнути",
    ]

    static let matchExact = 100
    static let matchPlural = 90
    static let matchPrefix = 70
    static let matchSubstring = 45
    static let matchSynonym = 60
    static let matchFuzzy = 30
    static let matchFuzzyPrefix = 18
    static let matchSubsequence = 8

    private static let fieldTitle = 20
    private static let fieldKeywords = 8
    private static let fieldContext = 0

    /// Every typed word, or a synonym of it from `SettingsRegistry.json`, has to match somewhere in the row; title matches beat keyword matches beat description matches.
    static func rank(
        _ candidates: [(row: ProfileSettingRow, section: String?)], query: String,
        synonyms: SettingsRegistry = .shared
    ) -> [ProfileSettingRow] {
        let terms = words(query).filter { !fillerWords.contains($0) }
        guard !terms.isEmpty else { return [] }
        let phrase = terms.joined(separator: " ")
        let squashed = terms.joined()
        let expansions = terms.map(synonyms.synonyms(of:))
        return candidates.enumerated().compactMap { index, candidate -> (index: Int, row: ProfileSettingRow, score: Int)? in
            let row = candidate.row
            let titles = [row.title, AppLanguage.text(row.title)].map(words)
            let titleTokens = titles.flatMap { $0 + adjacentJoins($0) }
            let context = [row.summary, candidate.section].compactMap { $0 }
                .flatMap { words($0) + words(AppLanguage.text($0)) }
            let fields: [(tokens: [String], bonus: Int)] = [
                (titleTokens, fieldTitle), (words(row.keywords), fieldKeywords), (context, fieldContext),
            ]
            var score = 0
            for (index, term) in terms.enumerated() {
                var best = 0
                for field in fields {
                    for token in field.tokens {
                        let match = tokenMatchScore(term, token)
                        if match > 0, match + field.bonus > best { best = match + field.bonus }
                        // "alerts" finds Notifications rows; a synonym counts a bit less than the word itself.
                        for synonym in expansions[index] where synonym == token || synonym + "s" == token {
                            let viaSynonym = matchSynonym + field.bonus
                            if viaSynonym > best { best = viaSynonym }
                        }
                    }
                }
                guard best > 0 else { return nil }
                score += best
            }
            if titles.contains(where: { $0.joined(separator: " ") == phrase || $0.joined() == squashed }) { score += 100 }
            else if titles.contains(where: { $0.joined(separator: " ").hasPrefix(phrase) }) { score += 40 }
            return (index, row, score)
        }.sorted {
            $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score
        }.map(\.row)
    }

    /// Lowercases and strips diacritics, then splits into letter/digit tokens.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: AppLanguage.locale)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Typos allowed for a typed word: none under 3 letters, one up to 4, two beyond.
    static func maxEdits(forLength length: Int) -> Int {
        if length < 3 { return 0 }
        return length <= 4 ? 1 : 2
    }

    /// How well one typed word matches one indexed word: exact > prefix > substring > fuzzy > subsequence.
    static func tokenMatchScore(_ term: String, _ token: String) -> Int {
        if term == token { return matchExact }
        let length = term.count
        if length > 3, term.hasSuffix("s"), String(term.dropLast()) == token { return matchPlural }
        if token.hasPrefix(term) { return matchPrefix }
        if length >= 3, token.contains(term) { return matchSubstring }
        let limit = maxEdits(forLength: length)
        if limit > 0 {
            let distance = boundedEditDistance(token, term, limit: limit)
            if distance <= limit { return matchFuzzy - distance * 5 }
            if length >= 4, token.count > length {
                let typedPrefix = boundedEditDistance(String(token.prefix(length)), term, limit: limit)
                if typedPrefix <= limit { return matchFuzzyPrefix - typedPrefix * 4 }
            }
        }
        if length >= 3, term.first == token.first, token.count <= length * 2, isSubsequence(term, of: token) {
            return matchSubsequence
        }
        return 0
    }

    private static func adjacentJoins(_ tokens: [String]) -> [String] {
        guard tokens.count > 1 else { return [] }
        return (0..<tokens.count - 1).map { tokens[$0] + tokens[$0 + 1] }
    }

    private static func isSubsequence(_ term: String, of token: String) -> Bool {
        var wanted = term.makeIterator()
        var next = wanted.next()
        for character in token where character == next {
            next = wanted.next()
            if next == nil { return true }
        }
        return next == nil
    }

    /// Optimal-string-alignment Damerau-Levenshtein distance (insert, delete, substitute, swap two
    /// neighbours), abandoning early. Returns `limit + 1` for anything farther than `limit`.
    static func boundedEditDistance(_ a: String, _ b: String, limit: Int) -> Int {
        if a == b { return 0 }
        let x = Array(a.unicodeScalars)
        let y = Array(b.unicodeScalars)
        let n = x.count
        let m = y.count
        if abs(n - m) > limit { return limit + 1 }
        if n == 0 || m == 0 { return max(n, m) }
        var older = [Int](repeating: 0, count: m + 1)
        var previous = Array(0...m)
        var current = [Int](repeating: 0, count: m + 1)
        for i in 1...n {
            current[0] = i
            var rowBest = i
            for j in 1...m {
                let substitution: Int = x[i - 1] == y[j - 1] ? 0 : 1
                var value = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + substitution)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] {
                    value = min(value, older[j - 2] + 1)
                }
                current[j] = value
                rowBest = min(rowBest, value)
            }
            if rowBest > limit { return limit + 1 }
            (older, previous, current) = (previous, current, older)
        }
        return min(previous[m], limit + 1)
    }
}

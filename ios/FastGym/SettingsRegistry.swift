import Foundation

/// Every Profile & Settings row as data, read from `SettingsRegistry.json`: its title, where it lives,
/// what kind of control it is, the words people use for it, and the values a setting Coach may change
/// takes. Settings search ranks these entries and Ask Coach gets them as context.
struct SettingsRegistry: Decodable {
    enum Kind: String, Decodable { case page, toggle, choice, form, text, image, action }

    struct Option: Decodable, Equatable {
        let value: String
        let synonyms: [String]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            value = try container.decode(String.self, forKey: .value)
            synonyms = try container.decodeIfPresent([String].self, forKey: .synonyms) ?? []
        }

        private enum CodingKeys: String, CodingKey { case value, synonyms }
    }

    struct Entry: Decodable {
        let id: String
        let title: String
        let summary: String?
        /// The pages a person taps through to reach the row, e.g. ["Settings", "Preferences"].
        let location: [String]
        let type: Kind
        let keywords: String
        let options: [Option]
        /// Coach may propose a change to this setting.
        let coach: Bool
        /// A value word on its own ("kg", "blue") is enough to name this setting.
        let valuesAlone: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            summary = try container.decodeIfPresent(String.self, forKey: .summary)
            location = try container.decode([String].self, forKey: .location)
            type = try container.decode(Kind.self, forKey: .type)
            keywords = try container.decodeIfPresent(String.self, forKey: .keywords) ?? ""
            options = try container.decodeIfPresent([Option].self, forKey: .options) ?? []
            coach = try container.decodeIfPresent(Bool.self, forKey: .coach) ?? false
            valuesAlone = try container.decodeIfPresent(Bool.self, forKey: .valuesAlone) ?? false
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, summary, location, type, keywords, options, coach, valuesAlone
        }

        /// Keywords plus every option value and the words for it, so "kilos" finds Weight unit.
        var searchText: String {
            ([keywords] + options.flatMap { [$0.value] + $0.synonyms }).joined(separator: " ")
        }
    }

    let version: Int
    let settings: [Entry]
    private let byID: [String: Entry]
    /// Folded word → the other words of its synonym group.
    private let synonymIndex: [String: [String]]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        settings = try container.decode([Entry].self, forKey: .settings)
        byID = Dictionary(settings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let groups = try container.decodeIfPresent([[String]].self, forKey: .synonyms) ?? []
        var index: [String: [String]] = [:]
        for group in groups {
            let words = Array(Set(group.flatMap(ProfileSettingsSearch.words)))
            for word in words { index[word, default: []] += words.filter { $0 != word } }
        }
        synonymIndex = index
    }

    private enum CodingKeys: String, CodingKey { case version, settings, synonyms }

    static let shared: SettingsRegistry = {
        guard let url = Bundle.main.url(forResource: "SettingsRegistry", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            assertionFailure("SettingsRegistry.json is missing from the app bundle")
            return empty
        }
        do { return try JSONDecoder().decode(SettingsRegistry.self, from: data) } catch {
            assertionFailure("SettingsRegistry.json does not decode: \(error)")
            return empty
        }
    }()

    private static var empty: SettingsRegistry {
        // swiftlint:disable:next force_try
        try! JSONDecoder().decode(SettingsRegistry.self, from: Data(#"{"version":0,"settings":[]}"#.utf8))
    }

    func entry(_ id: String) -> Entry? { byID[id] }

    /// Words that mean the same as a folded search word, e.g. "alerts" → "notifications", "reminder"….
    func synonyms(of word: String) -> [String] {
        if let words = synonymIndex[word] { return words }
        if word.count > 3, word.hasSuffix("s"), let words = synonymIndex[String(word.dropLast())] { return words }
        return []
    }

    /// What Ask Coach sends the model: every row with its path and control, and for settings Coach
    /// may change, the accepted values and the current one.
    @MainActor static func coachContext() -> [[String: Any]] {
        shared.settings.filter { !["header", "askCoach", "settings"].contains($0.id) }.map { entry in
            var item: [String: Any] = [
                "id": entry.id,
                "title": entry.title,
                "location": (entry.location + [entry.title]).joined(separator: " › "),
                "type": entry.type.rawValue,
            ]
            if let summary = entry.summary { item["summary"] = summary }
            if entry.coach, let setting = ProfileSettingChange.Setting.allCases.first(where: { $0.profileRow.id == entry.id }) {
                item["coachSetting"] = setting.rawValue
                item["values"] = entry.options.map(\.value)
                item["current"] = setting.currentValue
            }
            if JevSettingsLookup.enabled {
                if !entry.keywords.isEmpty { item["keywords"] = entry.keywords }
                let words = Dictionary(entry.options.filter { !$0.synonyms.isEmpty }.map { ($0.value, $0.synonyms.joined(separator: ", ")) }, uniquingKeysWith: { first, _ in first })
                if !words.isEmpty { item["valueWords"] = words }
            }
            return item
        }
    }
}

/// Reads a plain request such as "switch to kilos" or "turn off the streak reminder" on the device,
/// so Ask Coach can propose the change at once without asking the model.
enum SettingsIntent {
    private static let onWords: Set<String> = ["on", "enable", "enabled", "activate", "start", "show", "allow", "увімкнути", "увімкни", "ввімкнути", "увімк"]
    private static let offWords: Set<String> = ["off", "disable", "disabled", "deactivate", "stop", "hide", "mute", "silence", "вимкнути", "вимкни", "вимк"]
    /// Words that only carry the verb of a request.
    private static let requestWords: Set<String> = [
        "change", "set", "switch", "turn", "use", "make", "to", "into", "my", "the", "a", "please", "i", "want", "would", "like",
        "can", "you", "it", "me", "app", "in", "for", "of", "as", "unit", "units", "змінити", "зміни", "постав", "на", "мою", "мій",
    ]

    @MainActor static func change(for request: String, registry: SettingsRegistry = .shared) -> ProfileSettingChange? {
        let terms = mergingValuePairs(ProfileSettingsSearch.words(request), registry: registry)
        guard !terms.isEmpty, terms.count <= 10 else { return nil }
        let wantsOn = terms.contains(where: onWords.contains)
        let wantsOff = terms.contains(where: offWords.contains)
        var candidates: [(change: ProfileSettingChange, score: Int)] = []
        for setting in ProfileSettingChange.Setting.allCases {
            guard let entry = registry.entry(setting.profileRow.id) else { continue }
            let named = names(entry, in: terms)
            if setting.isToggle {
                guard named, wantsOn != wantsOff else { continue }
                candidates.append((ProfileSettingChange(setting: setting, value: wantsOn ? "on" : "off"), 2))
                continue
            }
            let matches = entry.options.filter { option in
                let words = ([option.value] + option.synonyms).flatMap(ProfileSettingsSearch.words)
                return terms.contains { term in words.contains { valueMatches(term, $0) } }
            }
            guard matches.count == 1, let option = matches.first, named || entry.valuesAlone else { continue }
            // The rest of the request must be about this setting, not something else that happens to share a word.
            let leftover = terms.filter { term in
                !requestWords.contains(term) && !(([option.value] + option.synonyms).flatMap(ProfileSettingsSearch.words).contains { valueMatches(term, $0) })
                    && !names(entry, in: [term])
            }
            guard leftover.isEmpty else { continue }
            candidates.append((ProfileSettingChange(setting: setting, value: option.value), named ? 2 : 1))
        }
        guard let best = candidates.max(by: { $0.score < $1.score }),
              candidates.filter({ $0.score == best.score }).count == 1 else { return nil }
        return best.change
    }

    /// "full screen" → "fullscreen" when the two words together are a value.
    private static func mergingValuePairs(_ terms: [String], registry: SettingsRegistry) -> [String] {
        let values = Set(registry.settings.filter(\.coach).flatMap(\.options).flatMap { [$0.value] + $0.synonyms }
            .flatMap(ProfileSettingsSearch.words))
        var merged: [String] = []
        var index = 0
        while index < terms.count {
            if index + 1 < terms.count, values.contains(terms[index] + terms[index + 1]) {
                merged.append(terms[index] + terms[index + 1])
                index += 2
            } else {
                merged.append(terms[index])
                index += 1
            }
        }
        return merged
    }

    /// The request names the setting itself: a title word or keyword, allowing small typos.
    private static func names(_ entry: SettingsRegistry.Entry, in terms: [String]) -> Bool {
        let titleWords = ProfileSettingsSearch.words(entry.title) + ProfileSettingsSearch.words(AppLanguage.text(entry.title))
        let keywordWords = ProfileSettingsSearch.words(entry.keywords)
        return terms.contains { term in
            guard !requestWords.contains(term), !onWords.contains(term), !offWords.contains(term) else { return false }
            return titleWords.contains { ProfileSettingsSearch.tokenMatchScore(term, $0) >= ProfileSettingsSearch.matchFuzzy - 5 }
                || keywordWords.contains { ProfileSettingsSearch.tokenMatchScore(term, $0) >= ProfileSettingsSearch.matchPlural }
        }
    }

    /// Value words must match whole: "kg", "kilos", or one typo in a long word like "ukranian".
    private static func valueMatches(_ term: String, _ word: String) -> Bool {
        if term == word { return true }
        if term.count > 3, term.hasSuffix("s"), String(term.dropLast()) == word { return true }
        return term.count >= 5 && ProfileSettingsSearch.boundedEditDistance(term, word, limit: 1) <= 1
    }
}

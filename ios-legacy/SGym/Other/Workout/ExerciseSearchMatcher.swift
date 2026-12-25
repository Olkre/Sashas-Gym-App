import Foundation

enum ExerciseSearchMatcher {
    /// Normalize catalog names once per library revision, and the query once
    /// per debounced filter pass. This preserves the existing fuzzy matcher.
    struct PreparedText {
        fileprivate let normalized: String
        fileprivate let compact: String
        fileprivate let words: [String]
        fileprivate let longestWordsFirst: [String]

        init(_ text: String) {
            normalized = ExerciseSearchMatcher.normalized(text.trimmingCharacters(in: .whitespacesAndNewlines))
            compact = normalized.filter { $0.isLetter || $0.isNumber }
            words = ExerciseSearchMatcher.words(in: normalized)
            longestWordsFirst = words.sorted { $0.count > $1.count }
        }
    }

    static func matches(_ candidate: String, query: String) -> Bool {
        matches(PreparedText(candidate), query: PreparedText(query))
    }

    static func matches(_ candidate: PreparedText, query: PreparedText) -> Bool {
        guard !query.normalized.isEmpty else { return true }
        if candidate.normalized.contains(query.normalized) { return true }
        if candidate.compact.contains(query.compact) { return true }
        let candidateWords = candidate.words
        guard !candidateWords.isEmpty, !query.words.isEmpty else { return false }

        var unmatchedCandidateWords = candidateWords
        for queryWord in query.longestWordsFirst {
            guard let matchIndex = unmatchedCandidateWords.firstIndex(where: {
                $0.contains(queryWord)
                    || (queryWord.hasPrefix($0) && queryWord.count - $0.count <= 2)
                    || isTypoMatch(queryWord, candidateWord: $0)
            }) else {
                return false
            }

            unmatchedCandidateWords.remove(at: matchIndex)
        }

        return true
    }

    /// Ranges in the original name, preserving its spelling and accents.
    static func highlightedRanges(in candidate: String, query: String) -> [Range<String.Index>] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, matches(candidate, query: query) else { return [] }

        func occurrences(of term: String) -> [Range<String.Index>] {
            var ranges: [Range<String.Index>] = []
            var start = candidate.startIndex
            while start < candidate.endIndex,
                  let range = candidate.range(
                    of: term,
                    options: [.caseInsensitive, .diacriticInsensitive],
                    range: start..<candidate.endIndex
                  ) {
                ranges.append(range)
                start = range.upperBound
            }
            return ranges
        }

        let phraseRanges = occurrences(of: query)
        if !phraseRanges.isEmpty { return phraseRanges }

        let compactQuery = normalized(query).filter { $0.isLetter || $0.isNumber }
        var compactCandidate = ""
        var originalRanges: [Range<String.Index>] = []
        for index in candidate.indices {
            let end = candidate.index(after: index)
            let folded = normalized(String(candidate[index])).filter { $0.isLetter || $0.isNumber }
            for character in folded {
                compactCandidate.append(character)
                originalRanges.append(index..<end)
            }
        }
        if !compactQuery.isEmpty, let range = compactCandidate.range(of: compactQuery) {
            let lower = compactCandidate.distance(from: compactCandidate.startIndex, to: range.lowerBound)
            let upper = compactCandidate.distance(from: compactCandidate.startIndex, to: range.upperBound)
            return [originalRanges[lower].lowerBound..<originalRanges[upper - 1].upperBound]
        }

        let wordRanges = candidate.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { $0.startIndex..<$0.endIndex }
        let ranges = words(in: query).flatMap { term -> [Range<String.Index>] in
            let literalRanges = occurrences(of: term)
            if !literalRanges.isEmpty { return literalRanges }
            return wordRanges.filter { matches(String(candidate[$0]), query: term) }
        }
        // A compact match such as “pullup” spans the punctuation in “Pull-Up”.
        if ranges.isEmpty { return [candidate.startIndex..<candidate.endIndex] }
        return ranges
    }

    /// Returns likely word completions for the final word being typed. This uses
    /// the same prefix and typo tolerance as exercise search, but orders the
    /// strongest matches first so it is suitable for keyboard suggestions.
    static func suggestedTerms(
        for query: String,
        candidates: [String],
        limit: Int = 3
    ) -> [String] {
        guard let fragment = words(in: query).last, !fragment.isEmpty else {
            return []
        }

        let normalizedFragment = normalized(fragment)
        return candidates
            .reduce(into: [String: String]()) { uniqueTerms, candidate in
                let key = normalized(candidate)
                guard !key.isEmpty, uniqueTerms[key] == nil else { return }
                uniqueTerms[key] = candidate
            }
            .values
            .filter { normalized($0) != normalizedFragment && matches($0, query: fragment) }
            .sorted {
                suggestionRank($0, fragment: normalizedFragment) < suggestionRank($1, fragment: normalizedFragment)
                    || (suggestionRank($0, fragment: normalizedFragment) == suggestionRank($1, fragment: normalizedFragment)
                        && $0.localizedCaseInsensitiveCompare($1) == .orderedAscending)
            }
            .prefix(limit)
            .map(\.self)
    }

    private static func suggestionRank(_ candidate: String, fragment: String) -> Int {
        let normalizedCandidate = normalized(candidate)

        if normalizedCandidate.hasPrefix(fragment) {
            return normalizedCandidate.count - fragment.count
        }

        if normalizedCandidate.contains(fragment) {
            return 100 + (normalizedCandidate.range(of: fragment)?.lowerBound.utf16Offset(in: normalizedCandidate) ?? 0)
        }

        return 200 + damerauLevenshteinDistance(
            fragment,
            normalizedCandidate,
            limit: fragment.count <= 5 ? 1 : 2
        )
    }

    private static func isTypoMatch(_ queryWord: String, candidateWord: String) -> Bool {
        let tolerance: Int
        switch queryWord.count {
        case 0...2:
            return false
        case 3...5:
            tolerance = 1
        default:
            tolerance = 2
        }

        guard abs(queryWord.count - candidateWord.count) <= tolerance else { return false }
        return damerauLevenshteinDistance(queryWord, candidateWord, limit: tolerance) <= tolerance
    }

    /// Optimal-string-alignment distance: insertion, deletion, substitution,
    /// and one adjacent transposition each cost a single edit.
    private static func damerauLevenshteinDistance(
        _ first: String,
        _ second: String,
        limit: Int
    ) -> Int {
        let firstCharacters = Array(first)
        let secondCharacters = Array(second)
        guard !firstCharacters.isEmpty else { return secondCharacters.count }
        guard !secondCharacters.isEmpty else { return firstCharacters.count }

        var previousPrevious: [Int]?
        var previous = Array(0...secondCharacters.count)

        for firstIndex in 1...firstCharacters.count {
            var current = Array(repeating: limit + 1, count: secondCharacters.count + 1)
            current[0] = firstIndex
            var rowMinimum = firstIndex

            for secondIndex in 1...secondCharacters.count {
                let substitutionCost = firstCharacters[firstIndex - 1] == secondCharacters[secondIndex - 1] ? 0 : 1
                var distance = min(
                    previous[secondIndex] + 1,
                    current[secondIndex - 1] + 1,
                    previous[secondIndex - 1] + substitutionCost
                )

                if firstIndex > 1,
                   secondIndex > 1,
                   let previousPrevious,
                   firstCharacters[firstIndex - 1] == secondCharacters[secondIndex - 2],
                   firstCharacters[firstIndex - 2] == secondCharacters[secondIndex - 1] {
                    distance = min(distance, previousPrevious[secondIndex - 2] + 1)
                }

                current[secondIndex] = distance
                rowMinimum = min(rowMinimum, distance)
            }

            if rowMinimum > limit {
                return limit + 1
            }

            previousPrevious = previous
            previous = current
        }

        return previous[secondCharacters.count]
    }

    private static func normalized(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    private static func words(in text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

package space.sgym.core.model

import java.text.Normalizer
import kotlin.math.abs
import kotlin.math.min

/**
 * Fuzzy exercise search, ported from iOS `ExerciseSearchMatcher.swift` so both
 * apps find the same exercises: substring, compact (ignores spaces/punctuation),
 * then per-word matching with prefix and small-typo tolerance.
 */
object ExerciseSearch {

    class Prepared(text: String) {
        internal val normalized = normalize(text.trim())
        internal val compact = normalized.filter { it.isLetterOrDigit() }
        internal val words = normalized.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        internal val longestWordsFirst = words.sortedByDescending { it.length }
    }

    fun matches(candidate: String, query: String): Boolean = matches(Prepared(candidate), Prepared(query))

    fun matches(candidate: Prepared, query: Prepared): Boolean {
        if (query.normalized.isEmpty()) return true
        if (query.normalized in candidate.normalized) return true
        if (query.compact.isNotEmpty() && query.compact in candidate.compact) return true
        if (candidate.words.isEmpty() || query.words.isEmpty()) return false

        val unmatched = candidate.words.toMutableList()
        for (queryWord in query.longestWordsFirst) {
            val index = unmatched.indexOfFirst { word ->
                queryWord in word ||
                    (queryWord.startsWith(word) && queryWord.length - word.length <= 2) ||
                    isTypoMatch(queryWord, word)
            }
            if (index < 0) return false
            unmatched.removeAt(index)
        }
        return true
    }

    /** Filters and orders: names starting with the query first, then alphabetical. */
    fun <T> filter(items: List<T>, query: String, name: (T) -> String): List<T> {
        val prepared = Prepared(query)
        if (prepared.normalized.isEmpty()) return items
        return items
            .filter { matches(Prepared(name(it)), prepared) }
            .sortedWith(compareBy({ !normalize(name(it)).startsWith(prepared.normalized) }, { name(it).lowercase() }))
    }

    private fun isTypoMatch(queryWord: String, candidateWord: String): Boolean {
        val tolerance = when (queryWord.length) {
            in 0..2 -> return false
            in 3..5 -> 1
            else -> 2
        }
        if (abs(queryWord.length - candidateWord.length) > tolerance) return false
        return distance(queryWord, candidateWord, tolerance) <= tolerance
    }

    /** Optimal-string-alignment distance with an early exit past [limit]. */
    private fun distance(a: String, b: String, limit: Int): Int {
        if (a.isEmpty()) return b.length
        if (b.isEmpty()) return a.length
        var prevPrev: IntArray? = null
        var prev = IntArray(b.length + 1) { it }
        for (i in 1..a.length) {
            val cur = IntArray(b.length + 1) { limit + 1 }
            cur[0] = i
            var rowMin = i
            for (j in 1..b.length) {
                val cost = if (a[i - 1] == b[j - 1]) 0 else 1
                var d = min(min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + cost)
                if (i > 1 && j > 1 && prevPrev != null && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
                    d = min(d, prevPrev[j - 2] + 1)
                }
                cur[j] = d
                rowMin = min(rowMin, d)
            }
            if (rowMin > limit) return limit + 1
            prevPrev = prev
            prev = cur
        }
        return prev[b.length]
    }

    private fun normalize(text: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()
}

package space.sgym.core.model

/**
 * Exact matches win. Equipment qualifiers may be omitted only when the name
 * identifies a single exercise; an ambiguous plan must never pick a lift at random.
 *
 * Direct Kotlin port of Fast Gym iOS `PlanExerciseMatcher.swift`.
 */
object PlanExerciseMatcher {
    fun resolve(name: String, catalog: List<Exercise>): Exercise? {
        val available = catalog.filter { !it.isArchived }
        val exact = available.firstOrNull { it.name.equals(name, ignoreCase = true) }
        if (exact != null) return exact

        fun normalize(value: String): String {
            return value.replace(Regex("""\s*\([^)]*\)\s*$"""), "")
                .trim()
                .lowercase()
                .split(Regex("""\s+"""))
                .joinToString(" ")
        }

        val target = normalize(name)
        if (target.isEmpty()) return null
        val matches = available.filter { normalize(it.name) == target }
        return if (matches.size == 1) matches[0] else null
    }
}

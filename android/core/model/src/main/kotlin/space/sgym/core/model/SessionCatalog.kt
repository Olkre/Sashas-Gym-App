package space.sgym.core.model

/**
 * Major muscle groups for the live workout's exercise list. Mirrors `MuscleGroup`
 * in Fast Gym iOS (ios/FastGym/Models.swift), so both apps file exercises the same way.
 */
enum class CatalogMuscleGroup(val title: String) {
    CHEST("Chest"),
    SHOULDERS("Shoulders"),
    BACK("Back"),
    BICEPS("Biceps"),
    TRICEPS("Triceps"),
    FOREARMS("Forearms"),
    CORE("Core"),
    UPPER_LEGS("Upper Legs"),
    CALVES("Calves"),
    OTHER("Other"),
    ;

    companion object {
        /** The group of the exercise's strongest muscle, then its only category, then its name. */
        fun of(exercise: Exercise): CatalogMuscleGroup {
            for (activation in exercise.muscles.sortedByDescending { it.percent }) {
                val group = forName(activation.name)
                if (group != OTHER) return group
            }
            exercise.categories.singleOrNull()?.let { category ->
                val group = forName(category)
                if (group != OTHER) return group
            }
            return forTitle(exercise.name)
        }

        fun forName(name: String): CatalogMuscleGroup = when (name.trim().lowercase()) {
            "biceps", "bicep", "brachialis" -> BICEPS
            "triceps", "tricep" -> TRICEPS
            "forearms", "forearm" -> FOREARMS
            "core", "abs", "abdominals", "obliques", "oblique" -> CORE
            "calves", "calf" -> CALVES
            "upper legs", "legs", "quadriceps", "quads", "hamstrings", "glutes", "adductors", "abductors" -> UPPER_LEGS
            "chest", "upper chest", "lower chest", "pecs", "pectorals" -> CHEST
            "shoulders", "front delts", "side delts", "rear delts", "delts" -> SHOULDERS
            "back", "upper back", "lower back", "lat", "lats", "traps", "trapezius", "neck" -> BACK
            else -> OTHER
        }

        fun forTitle(title: String): CatalogMuscleGroup {
            val text = title.lowercase()
            fun has(vararg parts: String) = parts.any { text.contains(it) }
            return when {
                has("bicep", "curl") -> BICEPS
                has("tricep", "pushdown", "skull crusher") -> TRICEPS
                has("forearm", "wrist curl", "wrist extension") -> FOREARMS
                text.startsWith("ab ") || has(" ab ", "abs", "oblique", "crunch", "plank", "core", "leg raise") -> CORE
                has("calf", "calves") -> CALVES
                has("quad", "hamstring", "glute", "adductor", "abductor", "upper leg", "squat", "lunge") -> UPPER_LEGS
                has("shoulder", "delt", "lateral raise") -> SHOULDERS
                has("chest", "pec", "bench") -> CHEST
                text.startsWith("row") || text.endsWith(" lat") ||
                    has("lat ", "pulldown", "pull down", "pull-up", "pullup", "chin-up", "chinup", " row", "deadlift", "back extension") -> BACK
                else -> OTHER
            }
        }

        fun fromTitle(title: String): CatalogMuscleGroup? = entries.firstOrNull { it.title.equals(title.trim(), ignoreCase = true) }
    }
}

/** The bottom pills: exercise types or muscle groups, with "All" first. */
enum class CatalogFilterMode { TYPES, MUSCLES }

/** What the live workout's exercise list is filtered by. */
data class CatalogQuery(
    val text: String = "",
    val type: ExerciseType? = null,
    val muscleGroup: CatalogMuscleGroup? = null,
)

/** One category heading and its exercise cards. */
data class CatalogSection(
    val group: CatalogMuscleGroup,
    val exercises: List<Exercise>,
    /** Holds an exercise already in the workout: a dot after the title, and the section leads. */
    val hasAdded: Boolean,
)

/**
 * The exercise list under the live workout, ported from Fast Gym iOS `SessionViewController.refreshResults`:
 * - Exercises already in the workout stay in their category, moved to the end of it.
 * - Categories holding one of them lead; the rest follow the weekly target order
 *   (least complete first, then least recently trained).
 * - A search keeps every category; with a muscle selected, that category leads.
 */
object SessionCatalog {
    /** Equipment pills in the usual order, then any other type present. Mirrors iOS `Equipment.types`. */
    private val typeOrder = listOf(
        ExerciseType.BARBELL, ExerciseType.DUMBBELL, ExerciseType.MACHINE, ExerciseType.CABLE, ExerciseType.SMITH,
        ExerciseType.CALISTHENICS, ExerciseType.HOLDS, ExerciseType.CARDIO, ExerciseType.ACTIVITY, ExerciseType.GENERAL,
    )

    fun types(catalog: List<Exercise>, keeping: ExerciseType? = null): List<ExerciseType> {
        val present = catalog.filterNot { it.isArchived }.map { it.type }.toSet() + listOfNotNull(keeping)
        return typeOrder.filter { it in present }
    }

    fun typeTitle(type: ExerciseType): String = when (type) {
        ExerciseType.SMITH -> "Smith"
        ExerciseType.CALISTHENICS -> "Calisthenics"
        ExerciseType.HOLDS -> "Holds"
        else -> type.label
    }

    /** Search prioritizes the selected scope. With no search, the scope limits the list. */
    fun rank(catalog: List<Exercise>, query: CatalogQuery, lastUsed: Map<String, Long>): List<Exercise> {
        val search = ExerciseSearch.Prepared(query.text)
        val searching = search.words.isNotEmpty()
        val matches = catalog.asSequence()
            .filterNot { it.isArchived }
            .mapNotNull { exercise ->
                val group = CatalogMuscleGroup.of(exercise)
                val inScope = (query.type == null || exercise.type == query.type) &&
                    (query.muscleGroup == null || group == query.muscleGroup)
                if (!searching) return@mapNotNull if (inScope) CatalogMatch(exercise, true, 0) else null

                val name = ExerciseSearch.Prepared(exercise.name)
                val nameRank = when {
                    name.normalized == search.normalized -> 0
                    name.normalized.startsWith(search.normalized) -> 1
                    ExerciseSearch.matches(name, search) -> 2
                    else -> 3
                }
                val metadata = exercise.categories + exercise.muscles.map { it.name } +
                    listOf(group.title, exercise.type.wire, exercise.type.label, typeTitle(exercise.type))
                val matchesMetadata = nameRank == 3 && metadata.any {
                    ExerciseSearch.matches(ExerciseSearch.Prepared(it), search)
                }
                if (nameRank < 3 || matchesMetadata) CatalogMatch(exercise, inScope, nameRank) else null
            }
        return matches.sortedWith(
            compareBy<CatalogMatch> { !it.inScope }
                .thenBy { it.nameRank }
                .thenByDescending { lastUsed[it.exercise.id] ?: Long.MIN_VALUE }
                .thenBy { it.exercise.name.lowercase() },
        ).map { it.exercise }.toList()
    }

    private data class CatalogMatch(val exercise: Exercise, val inScope: Boolean, val nameRank: Int)

    /** Weekly card order as a rank per lowercased category name. Mirrors iOS `WeeklyProgress.sorted`. */
    fun weeklyRanks(targets: List<WeeklyTarget>, sessionSets: Map<String, Int>): Map<String, Int> =
        targets.sortedWith(
            compareBy<WeeklyTarget> {
                val total = it.currentSets + (sessionSets[it.name.lowercase()] ?: 0)
                if (it.targetSets > 0) total.toDouble() / it.targetSets else 1.0
            }.thenBy { it.lastTrainedAt?.toEpochMilli() ?: 0L },
        ).mapIndexed { index, target -> target.name.lowercase() to index }.toMap()

    /** Sets logged in this workout per lowercased category name, for the weekly order. */
    fun sessionSetCounts(draft: WorkoutDraft?, catalog: Map<String, Exercise>): Map<String, Int> {
        val counts = mutableMapOf<String, Int>()
        draft?.exercises?.forEach { exercise ->
            val logged = exercise.sets.count { it.metrics.hasWork }
            if (logged == 0) return@forEach
            val group = catalog[exercise.exerciseId]?.let(CatalogMuscleGroup::of)
                ?: CatalogMuscleGroup.forTitle(exercise.name)
            val key = group.title.lowercase()
            counts[key] = (counts[key] ?: 0) + logged
        }
        return counts
    }

    fun sections(
        ranked: List<Exercise>,
        addedIds: Set<String>,
        weeklyRanks: Map<String, Int>,
        query: CatalogQuery,
    ): List<CatalogSection> {
        // Groups appear in the order of their best-ranked exercise, with "Other" last.
        val buckets = LinkedHashMap<CatalogMuscleGroup, MutableList<Exercise>>()
        ranked.forEach { buckets.getOrPut(CatalogMuscleGroup.of(it)) { mutableListOf() }.add(it) }
        buckets.remove(CatalogMuscleGroup.OTHER)?.let { buckets[CatalogMuscleGroup.OTHER] = it }
        var sections = buckets.entries.mapIndexed { index, (group, list) ->
            val (added, rest) = list.partition { it.id in addedIds }
            index to CatalogSection(group, rest + added, added.isNotEmpty())
        }.sortedWith(
            compareBy<Pair<Int, CatalogSection>> { if (it.second.hasAdded) 0 else 1 }
                .thenBy { weeklyRanks[it.second.group.title.lowercase()] ?: Int.MAX_VALUE }
                .thenBy { it.first },
        ).map { it.second }
        // While searching, the chosen category leads.
        if (query.text.isNotBlank() && query.muscleGroup != null) {
            val selected = sections.firstOrNull { it.group == query.muscleGroup }
            if (selected != null) sections = listOf(selected) + (sections - selected)
        }
        return sections
    }

    /** Short label like "today", "3d", "2wk" or "4mo". Mirrors iOS `Recency.label`. */
    fun recencyLabel(lastUsedMillis: Long, nowMillis: Long = System.currentTimeMillis()): String {
        val days = ((nowMillis - lastUsedMillis).coerceAtLeast(0) / 86_400_000L).toInt()
        return when {
            days == 0 -> "today"
            days < 7 -> "${days}d"
            days < 60 -> "${days / 7}wk"
            days < 365 -> "${days / 30}mo"
            else -> "${days / 365}y"
        }
    }
}

/**
 * The exercise sheet's draft row, like iOS: the planned sets come from [SetSuggestions.suggest]
 * (or last time's sets before history loads). Accepted sets count as done even when edited,
 * so the next suggestion is the planned set after the ones already logged.
 */
object SetSuggestion {
    /**
     * The sets to suggest, in order. Lifts use warm-up aware [SetSuggestions]; timed kinds (holds,
     * cardio, activities) repeat the newest workout's sets with their exact time, effort, quality or
     * distance, like iOS `timedSuggestion`.
     */
    fun plan(history: List<ProgressEntry>?, previous: List<SetMetrics>, kind: MetricsKind = MetricsKind.STRENGTH): List<SetMetrics> {
        val newestFirst = history?.sortedByDescending { entry -> entry.date }.orEmpty()
        if (kind != MetricsKind.STRENGTH) {
            val newest = newestFirst.firstOrNull { entry -> entry.sets.any { it.kind == kind && it.hasWork } }?.sets ?: previous
            return newest.filter { it.kind == kind && it.hasWork }.take(6)
        }
        val suggested = SetSuggestions.suggest(newestFirst)
        return (if (suggested.isNotEmpty()) suggested.map { it.toMetrics() } else previous)
            .filter { it.kind == MetricsKind.STRENGTH && it.hasWork }
    }

    fun next(plan: List<SetMetrics>, loggedCount: Int, kind: MetricsKind): SetMetrics? =
        plan.getOrNull(loggedCount)?.takeIf { it.kind == kind }

    /** A new set's values: the suggestion, else a copy of the last set, else last time's first set. */
    fun forNewSet(suggestion: SetMetrics?, logged: List<SetMetrics>, previous: List<SetMetrics>, kind: MetricsKind): SetMetrics {
        suggestion?.let { return it }
        logged.lastOrNull()?.let { return it.withMinimumReps() }
        previous.firstOrNull { it.kind == kind }?.let { return it.withMinimumReps() }
        return if (kind == MetricsKind.STRENGTH) SetMetrics(kind, reps = 8, weightLb = 0.0) else SetMetrics.empty(kind)
    }

    private fun SetMetrics.withMinimumReps() =
        if (kind == MetricsKind.STRENGTH) copy(reps = (reps ?: 0).coerceAtLeast(1)) else this
}

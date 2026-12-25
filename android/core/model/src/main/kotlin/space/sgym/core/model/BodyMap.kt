package space.sgym.core.model

import kotlin.math.ceil

/**
 * Weekly or session-level muscle usage summary (`home:muscleUsageSummary`).
 */
data class MuscleUsageItem(
    val name: String,
    val sets: Int,
    val activationWeightedSets: Double = sets.toDouble(),
    val exercises: List<MuscleUsageExercise> = emptyList(),
)

data class MuscleUsageExercise(
    val name: String,
    val sets: Double,
)

/**
 * Resolved anatomical region mapped to an SVG region ID (1..18).
 */
data class MuscleUsageDisplay(
    val id: Int,
    val name: String,
    val sets: Int,
    val activity: Double,
    val exercises: List<MuscleUsageExercise> = emptyList(),
)

enum class BodyMapGender(val label: String) {
    MALE("Male"),
    FEMALE("Female"),
    ;

    companion object {
        /** The profile's `gender` value; unknown and older profiles use the male figure, like iOS. */
        fun fromProfile(value: String?): BodyMapGender =
            if (value?.trim()?.lowercase() == "female") FEMALE else MALE
    }
}

/**
 * Maps exercise muscle names, categories, and anatomical aliases to SVG region IDs (1..18).
 * Matches iOS `MuscleMapResolver`.
 */
object MuscleMapResolver {
    val muscleMap: Map<Int, String> = mapOf(
        1 to "Lower Chest",
        2 to "Upper Chest",
        3 to "Triceps",
        4 to "Front Delts",
        5 to "Side Delts",
        6 to "Biceps",
        7 to "Lats",
        8 to "Rear Delts",
        9 to "Forearms",
        10 to "Abs",
        11 to "Obliques",
        12 to "Hamstrings",
        13 to "Quadriceps",
        14 to "Glutes",
        15 to "Traps",
        16 to "Calves",
        17 to "Lower Back",
        18 to "Neck",
    )

    private val aliases: Map<String, String> = mapOf(
        "back" to "lats",
        "lat" to "lats",
        "latissimus dorsi" to "lats",
        "quad" to "quadriceps",
        "quads" to "quadriceps",
        "glute" to "glutes",
        "gluteus" to "glutes",
        "calf" to "calves",
        "calfs" to "calves",
        "gastrocnemius" to "calves",
        "soleus" to "calves",
        "abdominals" to "abs",
        "oblique" to "obliques",
        "upper-chest" to "upper chest",
        "lower-back" to "lower back",
        "erector spinae" to "lower back",
        "front deltoids" to "front delts",
        "anterior deltoids" to "front delts",
        "anterior delts" to "front delts",
        "side deltoids" to "side delts",
        "lateral deltoids" to "side delts",
        "lateral delts" to "side delts",
        "rear deltoids" to "rear delts",
        "posterior deltoids" to "rear delts",
        "posterior delts" to "rear delts",
    )

    private val categoryMap: Map<String, List<Int>> = mapOf(
        "chest" to listOf(1, 2),
        "shoulder" to listOf(4, 5, 8),
        "shoulders" to listOf(4, 5, 8),
        "back" to listOf(7, 15, 17),
        "core" to listOf(10, 11),
        "abs core" to listOf(10, 11),
        "upper legs" to listOf(12, 13, 14),
        "legs" to listOf(12, 13, 14, 16),
        "arms" to listOf(3, 6, 9),
    )

    private val idByName: Map<String, Int> = muscleMap.entries.associate { (id, name) ->
        normalize(name) to id
    }

    fun normalize(name: String): String =
        name.trim()
            .lowercase()
            .replace('_', ' ')
            .replace('-', ' ')
            .split("\\s+".toRegex())
            .filter { it.isNotEmpty() }
            .joinToString(" ")

    fun resolveIds(name: String): List<Int> {
        val normalized = normalize(name)
        categoryMap[normalized]?.let { return it }
        val canonical = aliases[normalized] ?: normalized
        return idByName[canonical]?.let { listOf(it) } ?: emptyList()
    }

    fun name(id: Int): String = muscleMap[id] ?: "Muscle $id"

    /**
     * Aggregates raw muscle usage items into display items mapped to the 17 anatomy regions.
     */
    fun resolveDisplayItems(items: List<MuscleUsageItem>): List<MuscleUsageDisplay> {
        val setsByMuscleId = mutableMapOf<Int, Int>()
        val activityByMuscleId = mutableMapOf<Int, Double>()
        val exercisesByMuscleId = mutableMapOf<Int, MutableList<MuscleUsageExercise>>()

        for (item in items) {
            val mapIds = resolveIds(item.name)
            if (mapIds.isEmpty()) continue

            val setsPerRegion = maxOf(1, ceil(item.sets.toDouble() / mapIds.size.toDouble()).toInt())
            val activityPerRegion = item.activationWeightedSets / mapIds.size.toDouble()

            for (mapId in mapIds) {
                setsByMuscleId[mapId] = (setsByMuscleId[mapId] ?: 0) + setsPerRegion
                activityByMuscleId[mapId] = (activityByMuscleId[mapId] ?: 0.0) + activityPerRegion
                val list = exercisesByMuscleId.getOrPut(mapId) { mutableListOf() }
                list.addAll(item.exercises)
            }
        }

        return setsByMuscleId.map { (mapId, sets) ->
            MuscleUsageDisplay(
                id = mapId,
                name = name(mapId),
                sets = sets,
                activity = activityByMuscleId[mapId] ?: sets.toDouble(),
                exercises = exercisesByMuscleId[mapId]?.distinctBy { it.name } ?: emptyList(),
            )
        }.sortedBy { it.id }
    }
}

/**
 * Weekly-goal body-map fill: primary-biased activation-weighted work.
 * Matches iOS `WeeklyProgress.goalFillScore`.
 */
object BodyMapGoalFill {
    /** Primary work keeps full weighted credit; secondary (avg activation under 60%) is scaled again. */
    fun score(sets: Int, activity: Double): Double {
        val weighted = maxOf(0.0, activity)
        if (sets <= 0) return weighted
        val averageActivation = weighted / sets.toDouble()
        return if (averageActivation >= 0.6) weighted else weighted * averageActivation
    }
}

/**
 * Resolves targets for anatomical regions based on weekly training targets.
 */
object MuscleMapTargetResolver {
    private val categoryByMuscleId: Map<Int, String> = mapOf(
        1 to "chest",
        2 to "chest",
        3 to "triceps",
        4 to "shoulders",
        5 to "shoulders",
        6 to "biceps",
        7 to "back",
        8 to "shoulders",
        9 to "forearms",
        10 to "core",
        11 to "core",
        12 to "upper legs",
        13 to "upper legs",
        14 to "upper legs",
        15 to "back",
        16 to "calves",
        17 to "back",
        18 to "back",
    )

    /**
     * The weekly goal a region is measured against: its whole category goal.
     * Dividing it among the category's regions would count one set once on the
     * weekly tile but again in full on every muscle it hits, so a category at
     * 5/12 could paint its prime mover as complete.
     */
    fun targetSets(muscleId: Int, targets: List<WeeklyTarget>?): Float? {
        val category = categoryByMuscleId[muscleId] ?: return null
        val target = targets?.firstOrNull { it.name.trim().lowercase() == category } ?: return null
        return target.targetSets.toFloat()
    }

    /** Focused (primary-category) sets for this region's weekly tile. */
    fun focusedSets(muscleId: Int, targets: List<WeeklyTarget>?): Int? {
        val category = categoryByMuscleId[muscleId] ?: return null
        val target = targets?.firstOrNull { it.name.trim().lowercase() == category } ?: return null
        return target.currentSets
    }
}

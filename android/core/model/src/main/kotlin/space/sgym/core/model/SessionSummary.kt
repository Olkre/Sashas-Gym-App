package space.sgym.core.model

import java.time.Instant

/**
 * Summary data computed for a completed workout, displayed on the celebratory
 * post-workout summary screen and in session details.
 */
data class SessionSummaryData(
    val title: String,
    val startedAt: Instant,
    val endedAt: Instant,
    val durationMinutes: Int,
    val exerciseCount: Int,
    val setCount: Int,
    val volumeLb: Double,
    val personalRecordNames: List<String> = emptyList(),
    val muscleUsage: List<MuscleUsageItem> = emptyList(),
    val exercises: List<SummaryExercise> = emptyList(),
    val muscleCategories: Map<CatalogMuscleGroup, Int> = emptyMap(),
) {
    fun formattedDuration(): String {
        val hours = durationMinutes / 60
        val mins = durationMinutes % 60
        return if (hours > 0) "${hours}h ${mins}m" else "${mins}m"
    }

    fun formattedVolume(unit: WeightUnit): String {
        val displayWeight = unit.fromLb(volumeLb)
        return if (displayWeight >= 1000) {
            String.format(java.util.Locale.US, "%.1fk %s", displayWeight / 1000, unit.symbol)
        } else {
            String.format(java.util.Locale.US, "%.0f %s", displayWeight, unit.symbol)
        }
    }
}

data class SummaryExercise(
    val name: String,
    val type: ExerciseType,
    val sets: List<SetMetrics>,
)

object SessionSummaryBuilder {
    fun build(
        draft: WorkoutDraft,
        catalogExercises: Map<String, Exercise> = emptyMap(),
        endedAtMillis: Long = System.currentTimeMillis(),
    ): SessionSummaryData {
        val durationMillis = maxOf(0L, endedAtMillis - draft.startedAtMillisMillisSafe(draft.startedAtMillis))
        val durationMinutes = (durationMillis / 60_000L).toInt()

        val activeExercises = draft.exercises.mapNotNull { exercise ->
            val logged = exercise.sets.filter { it.metrics.hasWork }
            if (logged.isEmpty()) null else exercise.copy(sets = logged)
        }
        val title = if (activeExercises.isEmpty()) {
            "Workout complete"
        } else {
            activeExercises.take(2).joinToString(" + ") { it.name }
        }

        var totalVolume = 0.0
        val prNames = mutableListOf<String>()
        val muscleMap = mutableMapOf<String, Pair<Int, Double>>()
        val exerciseMuscleMap = mutableMapOf<String, MutableList<MuscleUsageExercise>>()
        val muscleCategories = mutableMapOf<CatalogMuscleGroup, Int>()

        val summaryExercises = activeExercises.map { draftExercise ->
            val catalog = catalogExercises[draftExercise.exerciseId]
            val metricsList = draftExercise.sets.map { it.metrics }
            val category = catalog?.let(CatalogMuscleGroup::of) ?: CatalogMuscleGroup.forTitle(draftExercise.name)
            muscleCategories[category] = (muscleCategories[category] ?: 0) + metricsList.size

            for (metrics in metricsList) {
                val weight = metrics.weightLb ?: 0.0
                val reps = metrics.reps ?: 0
                totalVolume += weight * reps
            }

            if (hasPersonalRecord(draftExercise)) {
                prNames.add(draftExercise.name)
            }

            val activations = catalog?.muscles ?: emptyList()
            if (activations.isNotEmpty()) {
                val setCount = draftExercise.sets.size
                for (act in activations) {
                    val weighted = setCount * (act.percent / 100.0)
                    val current = muscleMap.getOrDefault(act.name, 0 to 0.0)
                    muscleMap[act.name] = (current.first + setCount) to (current.second + weighted)
                    val list = exerciseMuscleMap.getOrPut(act.name) { mutableListOf() }
                    list.add(MuscleUsageExercise(draftExercise.name, weighted))
                }
            } else {
                val inferredIds = MuscleMapResolver.resolveIds(draftExercise.name)
                val setCount = draftExercise.sets.size
                for (id in inferredIds) {
                    val regionName = MuscleMapResolver.name(id)
                    val current = muscleMap.getOrDefault(regionName, 0 to 0.0)
                    muscleMap[regionName] = (current.first + setCount) to (current.second + setCount.toDouble())
                    val list = exerciseMuscleMap.getOrPut(regionName) { mutableListOf() }
                    list.add(MuscleUsageExercise(draftExercise.name, setCount.toDouble()))
                }
            }

            SummaryExercise(
                name = draftExercise.name,
                type = draftExercise.type,
                sets = metricsList,
            )
        }

        val muscleItems = muscleMap.map { (name, pair) ->
            MuscleUsageItem(
                name = name,
                sets = pair.first,
                activationWeightedSets = pair.second,
                exercises = exerciseMuscleMap[name]?.distinctBy { it.name } ?: emptyList(),
            )
        }.sortedByDescending { it.activationWeightedSets }

        return SessionSummaryData(
            title = title,
            startedAt = Instant.ofEpochMilli(draft.startedAtMillisMillisSafe(draft.startedAtMillis)),
            endedAt = Instant.ofEpochMilli(endedAtMillis),
            durationMinutes = durationMinutes,
            exerciseCount = activeExercises.size,
            setCount = activeExercises.sumOf { it.sets.size },
            volumeLb = totalVolume,
            personalRecordNames = prNames.distinct(),
            muscleUsage = muscleItems,
            exercises = summaryExercises,
            muscleCategories = muscleCategories,
        )
    }

    fun buildFromSession(
        session: WorkoutSession,
        catalogExercises: Map<String, Exercise> = emptyMap(),
    ): SessionSummaryData {
        val startMillis = session.startedAt.toEpochMilli()
        val endMillis = session.endedAt?.toEpochMilli() ?: System.currentTimeMillis()
        val durationMillis = maxOf(0L, endMillis - startMillis)
        val durationMinutes = (durationMillis / 60_000L).toInt()

        val activeLogs = session.exercises.filter { it.sets.isNotEmpty() }
        val title = session.title ?: if (activeLogs.isEmpty()) "Workout" else activeLogs.take(2).joinToString(" + ") { it.name }

        var totalVolume = 0.0
        val muscleMap = mutableMapOf<String, Pair<Int, Double>>()
        val exerciseMuscleMap = mutableMapOf<String, MutableList<MuscleUsageExercise>>()

        val summaryExercises = activeLogs.map { log ->
            val catalog = catalogExercises[log.exerciseId]
            val metricsList = log.sets.map { it.metrics }

            for (m in metricsList) {
                totalVolume += (m.weightLb ?: 0.0) * (m.reps ?: 0)
            }

            val activations = catalog?.muscles ?: emptyList()
            val setCount = log.sets.size
            if (activations.isNotEmpty()) {
                for (act in activations) {
                    val weighted = setCount * (act.percent / 100.0)
                    val current = muscleMap.getOrDefault(act.name, 0 to 0.0)
                    muscleMap[act.name] = (current.first + setCount) to (current.second + weighted)
                    val list = exerciseMuscleMap.getOrPut(act.name) { mutableListOf() }
                    list.add(MuscleUsageExercise(log.name, weighted))
                }
            } else {
                val inferredIds = MuscleMapResolver.resolveIds(log.name)
                for (id in inferredIds) {
                    val regionName = MuscleMapResolver.name(id)
                    val current = muscleMap.getOrDefault(regionName, 0 to 0.0)
                    muscleMap[regionName] = (current.first + setCount) to (current.second + setCount.toDouble())
                    val list = exerciseMuscleMap.getOrPut(regionName) { mutableListOf() }
                    list.add(MuscleUsageExercise(log.name, setCount.toDouble()))
                }
            }

            SummaryExercise(log.name, log.type, metricsList)
        }

        val muscleItems = muscleMap.map { (name, pair) ->
            MuscleUsageItem(
                name = name,
                sets = pair.first,
                activationWeightedSets = pair.second,
                exercises = exerciseMuscleMap[name]?.distinctBy { it.name } ?: emptyList(),
            )
        }.sortedByDescending { it.activationWeightedSets }

        return SessionSummaryData(
            title = title,
            startedAt = session.startedAt,
            endedAt = session.endedAt ?: Instant.ofEpochMilli(endMillis),
            durationMinutes = durationMinutes,
            exerciseCount = activeLogs.size,
            setCount = activeLogs.sumOf { it.sets.size },
            volumeLb = totalVolume,
            muscleUsage = muscleItems,
            exercises = summaryExercises,
        )
    }

    private fun WorkoutDraft.startedAtMillisMillisSafe(millis: Long): Long {
        return if (millis > 0) millis else System.currentTimeMillis()
    }

    private fun hasPersonalRecord(exercise: DraftExercise): Boolean {
        val currentBest = exercise.sets.mapNotNull { set ->
            val w = set.metrics.weightLb ?: 0.0
            val r = set.metrics.reps ?: 0
            if (w > 0.0 && r > 0) w to r else null
        }.maxWithOrNull(compareBy<Pair<Double, Int>> { it.first }.thenBy { it.second }) ?: return false

        val previousBest = exercise.previous.mapNotNull { set ->
            val w = set.weightLb ?: 0.0
            val r = set.reps ?: 0
            if (w > 0.0 && r > 0) w to r else null
        }.maxWithOrNull(compareBy<Pair<Double, Int>> { it.first }.thenBy { it.second }) ?: return false

        return currentBest.first > previousBest.first ||
            (currentBest.first == previousBest.first && currentBest.second > previousBest.second)
    }
}

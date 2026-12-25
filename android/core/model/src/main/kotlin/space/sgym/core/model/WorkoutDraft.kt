package space.sgym.core.model

import kotlinx.serialization.Serializable

/**
 * The workout being logged. It lives on the device first and is mirrored to
 * Convex with `sessions:commitWorkoutSnapshot`, which matches sets by
 * [DraftSet.clientSetId] so repeated syncs never duplicate them.
 */
@Serializable
data class WorkoutDraft(
    /** Null until the first sync creates the server session. */
    val sessionId: String? = null,
    /** Stable key persisted before the first server commit, including retries. */
    val clientWorkoutId: String? = null,
    val startedAtMillis: Long,
    val exercises: List<DraftExercise> = emptyList(),
    val state: DraftState = DraftState.ACTIVE,
    val endedAtMillis: Long? = null,
    /** Bumped on every local change; sync records the revision it sent. */
    val revision: Long = 0,
    val syncedRevision: Long = -1,
    /** When the current rest timer ends, if one is running. */
    val restEndsAtMillis: Long? = null,
    /** Attached session photo URL, if one is uploaded. */
    val imageUrl: String? = null,
    /** Last acknowledged local snapshot, for preserving edits made by a workout partner. */
    val syncedExercises: List<DraftExercise>? = null,
    /** Imported plan targets per exercise id, first one next; see [PlannedTargets]. Device-only. */
    val plannedTargets: Map<String, List<SetMetrics>> = emptyMap(),
) {
    val isSynced: Boolean get() = syncedRevision >= revision && sessionId != null
    val setCount: Int get() = exercises.sumOf { it.sets.size }
}

@Serializable
enum class DraftState { ACTIVE, FINISHING, DISCARDING }

@Serializable
data class LiveSetSuggestion(
    val id: String,
    val metrics: SetMetrics,
    val source: String? = null,
)

@Serializable
data class DraftExercise(
    val exerciseId: String,
    val name: String,
    val type: ExerciseType,
    val sets: List<DraftSet> = emptyList(),
    /** The exercise's chosen icon, when known; see [Exercise.icon]. */
    val icon: String? = null,
    /** Sets from the last time this exercise was done, used to prefill new sets. */
    val previous: List<SetMetrics> = emptyList(),
    /** Server-authored live set suggestions (e.g. from Coach / MCP during the workout). */
    val liveSetSuggestions: List<LiveSetSuggestion> = emptyList(),
)

/** Longest set note the editors let you type; the server still accepts older, longer notes. */
const val SET_NOTE_MAX_LENGTH = 200

fun clampSetNote(text: String): String = if (text.length > SET_NOTE_MAX_LENGTH) text.take(SET_NOTE_MAX_LENGTH) else text

@Serializable
data class DraftSet(
    val clientSetId: String,
    val metrics: SetMetrics,
    /** Server id, known for sets loaded from an existing session. */
    val serverSetId: String? = null,
    /** Optional set-level note or cue (e.g. RPE, machine settings, cues). */
    val notes: String? = null,
)

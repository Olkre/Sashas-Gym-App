package space.sgym.feature.workout

import androidx.compose.foundation.layout.height
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue

/** Hold-and-drag reordering for one logged set row (see [ExerciseLogPage]). */
internal class SetReorder(
    /** The drag began; [step] is one row's height plus the gap, in px. */
    val onStart: (step: Float) -> Unit,
    /** Total vertical travel since the drag began, in px. */
    val onDrag: (dy: Float) -> Unit,
    val onEnd: (cancelled: Boolean) -> Unit,
)

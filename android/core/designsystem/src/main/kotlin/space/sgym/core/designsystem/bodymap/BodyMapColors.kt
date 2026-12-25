package space.sgym.core.designsystem.bodymap

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import space.sgym.core.model.BodyMapGoalFill
import space.sgym.core.model.MuscleMapTargetResolver
import space.sgym.core.model.MuscleUsageDisplay
import space.sgym.core.model.WeeklyTarget

object BodyMapColors {
    private val LightBody = Color(0xFFDFE3E7)
    private val DarkBody = Color(0xFF575E6E)
    private val DefaultAccent = Color(0xFF30A32E)

    private val DefaultPalette = listOf(
        Color(0xFFFFFA70),
        Color(0xFFFFD91C),
        Color(0xFFC7E300),
        Color(0xFF7DD640),
        DefaultAccent,
        Color(0xFF26DB23),
    )

    fun bodyColor(isDark: Boolean): Color = if (isDark) DarkBody else LightBody

    fun activityColor(rawRatio: Float, accent: Color? = null): Color {
        val palette = if (accent == null || accent == DefaultAccent) DefaultPalette else listOf(
            lerp(accent, Color.White, 0.85f),
            lerp(accent, Color.White, 0.65f),
            lerp(accent, Color.White, 0.40f),
            accent,
            lerp(accent, Color.Black, 0.15f),
            lerp(accent, Color.Black, 0.30f),
        )
        val scaled = rawRatio.coerceIn(0f, 1f) * (palette.size - 1)
        val index = scaled.toInt().coerceAtMost(palette.lastIndex - 1)
        return lerp(palette[index], palette[index + 1], scaled - index)
    }

    /**
     * Computes the display color for a specific muscle ID given active data and goals.
     */
    fun colorForMuscle(
        id: Int,
        items: List<MuscleUsageDisplay>,
        weeklyTargets: List<WeeklyTarget>?,
        isDark: Boolean,
        accent: Color? = null,
    ): Color {
        val item = items.firstOrNull { it.id == id }
        if (item == null || (item.sets <= 0 && item.activity <= 0.0)) {
            return bodyColor(isDark)
        }

        val targetSets = MuscleMapTargetResolver.targetSets(id, weeklyTargets)
        val focusedSets = MuscleMapTargetResolver.focusedSets(id, weeklyTargets)
        val ratio: Float = if (targetSets != null && targetSets > 0f) {
            // Match weekly tiles: secondary volume must not paint when focused sets are 0.
            val focused = focusedSets ?: 0
            if (focused <= 0) {
                return bodyColor(isDark)
            }
            // Activation-weighted, primary-biased score vs the category goal, never
            // fuller than the category's own weekly tile.
            val fill = (BodyMapGoalFill.score(item.sets, item.activity) / targetSets).toFloat()
            minOf(fill, focused / targetSets)
        } else if (weeklyTargets != null) {
            return bodyColor(isDark)
        } else {
            val maxActivity = maxOf(3.0, items.maxOfOrNull { it.activity } ?: 0.0)
            (item.activity / maxActivity).toFloat()
        }

        return activityColor(ratio, accent)
    }
}

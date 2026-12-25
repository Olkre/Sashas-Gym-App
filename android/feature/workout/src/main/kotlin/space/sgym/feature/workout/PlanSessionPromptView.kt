package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import android.content.SharedPreferences
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import kotlin.math.ceil
import kotlinx.coroutines.delay
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.PlanningTraces

/**
 * iOS `AIPlanVisibility` and `PlanTiming`: "Hide for today" for the plan card and "Plan this
 * session", and how long recent plans took here so the planning bar is paced by real generations.
 */
internal class PlanPrefs(private val prefs: SharedPreferences) {
    private val today: String get() = LocalDate.now().toString()

    var hiddenToday: Boolean
        get() = prefs.getString(HIDDEN_DAY, null) == today
        set(value) = prefs.edit().putString(HIDDEN_DAY, if (value) today else null).apply()

    val expectedSeconds: Double
        get() = PlanningTraces.expectedSeconds(
            prefs.getString(TIMINGS, null)?.split(',')?.mapNotNull { it.toDoubleOrNull() }.orEmpty(),
        )

    fun record(seconds: Double) {
        if (seconds <= 1 || seconds >= 120) return
        val recent = prefs.getString(TIMINGS, null)?.split(',')?.mapNotNull { it.toDoubleOrNull() }.orEmpty() + seconds
        prefs.edit().putString(TIMINGS, recent.takeLast(7).joinToString(",")).apply()
    }

    private companion object {
        const val HIDDEN_DAY = "aiPlanHiddenDay"
        const val TIMINGS = "planGenerationSeconds"
    }
}

/**
 * iOS `PlanSessionPromptView`: under the body map while the workout is empty and no plan waits.
 * Tapping asks Coach to plan this session; it then grows into a "thinking" view with a progress bar
 * paced by recent plans and short lines about the user's week that blur in one after another.
 */
@Composable
internal fun PlanSessionPrompt(
    phase: PlanPhase,
    traces: List<List<PlanningTraces.Part>>,
    expectedSeconds: Double,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accent = MaterialTheme.colorScheme.primary
    val busy = phase != PlanPhase.IDLE
    val expected = expectedSeconds.coerceAtLeast(4.0)
    var elapsed by remember(busy) { mutableDoubleStateOf(0.0) }
    var shown by remember(busy) { mutableIntStateOf(if (busy) 1 else 0) }
    LaunchedEffect(phase) {
        if (phase != PlanPhase.THINKING) return@LaunchedEffect
        val start = withFrameMillis { it }
        while (true) withFrameMillis { elapsed = (it - start) / 1000.0 }
    }
    // First line right away, the rest spread over most of the expected time.
    LaunchedEffect(phase, traces.size) {
        if (phase == PlanPhase.READY) { shown = traces.size; return@LaunchedEffect }
        if (phase != PlanPhase.THINKING) return@LaunchedEffect
        val spacing = (expected * 0.75 / traces.size.coerceAtLeast(1)).coerceIn(0.7, 2.4)
        while (shown < traces.size) {
            delay((spacing * 1000).toLong())
            shown++
        }
    }
    val progress = when (phase) {
        PlanPhase.IDLE -> 0f
        PlanPhase.THINKING -> PlanningTraces.progress(elapsed, expected).toFloat()
        PlanPhase.READY -> 1f
    }
    val pulse = rememberInfiniteTransition(label = "plan-pulse")
    val iconPulse by pulse.animateFloat(1f, 0.82f, infiniteRepeatable(tween(1100), RepeatMode.Reverse), label = "icon")

    Surface(
        onClick = onClick,
        enabled = !busy,
        shape = RoundedCornerShape(22.dp),
        color = accent.copy(alpha = 0.08f),
        modifier = modifier.fillMaxWidth().animateContentSize(spring(dampingRatio = 1f, stiffness = 500f)),
    ) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val modifierIcon = Modifier
                    .size(26.dp)
                    .then(if (phase == PlanPhase.THINKING) Modifier.scale(iconPulse).alpha(0.6f + 0.4f * iconPulse) else Modifier)
                if (phase == PlanPhase.READY) Icon(FastIcons.CheckmarkCircleFill, contentDescription = null, tint = accent, modifier = modifierIcon)
                else Icon(
                    FastIcons.Sparkles,
                    contentDescription = null,
                    tint = accent,
                    modifier = modifierIcon,
                )
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(
                        when (phase) {
                            PlanPhase.IDLE -> "Plan this session"
                            PlanPhase.THINKING -> "Planning your session…"
                            PlanPhase.READY -> "Plan ready"
                        },
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    )
                    Text(
                        if (busy) "Reading your week" else "Coach picks what you’re behind on this week",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (phase == PlanPhase.THINKING) {
                    val left = ceil(expected - elapsed).toInt()
                    Text(
                        if (left > 0) "~$left s" else "Almost…",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                } else if (!busy) {
                    Icon(FastIcons.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (busy) {
                Spacer(Modifier.height(12.dp))
                Canvas(Modifier.fillMaxWidth().height(4.dp).blurIn(Unit)) {
                    drawLine(accent.copy(alpha = 0.14f), center.copy(x = 0f), center.copy(x = size.width), size.height, StrokeCap.Round)
                    if (progress > 0f) drawLine(accent, center.copy(x = 0f), center.copy(x = size.width * progress), size.height, StrokeCap.Round)
                }
                Spacer(Modifier.height(10.dp))
                traces.take(shown).forEachIndexed { index, line ->
                    TraceLine(line, done = index < shown - 1 || phase == PlanPhase.READY, accent = accent, modifier = Modifier.blurIn(index, 80))
                }
            }
        }
    }
}

@Composable
private fun TraceLine(parts: List<PlanningTraces.Part>, done: Boolean, accent: Color, modifier: Modifier) {
    val pulse = rememberInfiniteTransition(label = "trace")
    val dot by pulse.animateFloat(1f, 0.3f, infiniteRepeatable(tween(600), RepeatMode.Reverse), label = "dot")
    Row(modifier.fillMaxWidth().height(24.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(22.dp), contentAlignment = Alignment.Center) {
            AnimatedContent(done, transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(200)) }, label = "mark") { finished ->
                if (finished) Icon(FastIcons.Checkmark, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(14.dp))
                else Box(Modifier.size(6.dp).alpha(dot).background(accent, CircleShape))
            }
        }
        Spacer(Modifier.width(8.dp))
        Text(
            buildAnnotatedString {
                parts.forEach { part ->
                    withStyle(
                        if (part.bold) SpanStyle(fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurface)
                        else SpanStyle(fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.onSurfaceVariant),
                    ) { append(part.text) }
                }
            },
            fontSize = 14.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

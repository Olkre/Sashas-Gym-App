package space.sgym.feature.settings

import android.os.Build
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.BarbellPlates
import space.sgym.core.model.EarnedBadge

/**
 * Shows the badge congratulation over the app when badges are waiting (after a workout is saved, or
 * when Badges finds something new). Put it once at the app root.
 */
@Composable
fun BadgeCelebrationHost(viewModel: BadgeCelebrationViewModel = hiltViewModel()) {
    val badges by viewModel.celebrations.collectAsStateWithLifecycle()
    if (badges.isNotEmpty()) BadgeCelebration(badges, onDismiss = viewModel::dismiss)
}

/**
 * iOS `BadgeCelebrationView`: newly earned badges take over the screen once. Plate milestones load
 * a barbell plate by plate while the weight counts up; other badges strike a medal. The text then
 * blurs in line by line, with any other badges earned at the same time as chips.
 */
@Composable
fun BadgeCelebration(badges: List<EarnedBadge>, onDismiss: () -> Unit) {
    val hero = badges.first()
    val others = badges.drop(1)
    val haptics = LocalHapticFeedback.current
    val plates = remember(hero) { hero.lift?.let { BarbellPlates.perSide(hero.target) } }
    // Seconds until the illustration's big moment; the text follows it.
    val climaxMillis = if (plates != null) 350 + plates.size * 170 + 250 else 650
    var canDismiss by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(climaxMillis.toLong())
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        delay(400)
        canDismiss = true
    }
    Dialog(onDismissRequest = { if (canDismiss) onDismiss() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(
            Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.55f))
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { if (canDismiss) onDismiss() },
            contentAlignment = Alignment.Center,
        ) {
            Column(
                Modifier.padding(horizontal = 28.dp).fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                if (plates != null) BarbellLoad(hero.target, plates) else MedalStrike()
                Spacer(Modifier.height(28.dp))
                val eyebrow = if (others.isEmpty()) "Badge unlocked" else "${others.size + 1} badges unlocked"
                Text(
                    eyebrow.uppercase(),
                    color = MaterialTheme.colorScheme.primary,
                    fontWeight = FontWeight.Bold,
                    fontSize = 13.sp,
                    letterSpacing = 1.2.sp,
                    modifier = Modifier.reveal(climaxMillis).semantics { liveRegion = LiveRegionMode.Polite },
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    hero.name,
                    fontSize = 30.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                    color = Color.White,
                    modifier = Modifier.reveal(climaxMillis + 70),
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    hero.description,
                    fontSize = 16.sp,
                    textAlign = TextAlign.Center,
                    color = Color.White.copy(alpha = 0.75f),
                    modifier = Modifier.reveal(climaxMillis + 140),
                )
                if (others.isNotEmpty()) {
                    Spacer(Modifier.height(22.dp))
                    val shown = others.take(3)
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.reveal(climaxMillis + 210),
                    ) {
                        shown.forEach { BadgeChip(it.name) }
                        if (others.size > shown.size) BadgeChip("+ ${others.size - shown.size} more in Badges")
                    }
                }
                Spacer(Modifier.height(30.dp))
                Button(
                    onClick = onDismiss,
                    enabled = canDismiss,
                    colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary),
                    modifier = Modifier.fillMaxWidth().height(54.dp).reveal(climaxMillis + 280),
                ) { Text("Nice!", fontSize = 17.sp, fontWeight = FontWeight.SemiBold) }
            }
        }
    }
}

/** Blur-in after [delayMillis]: from a soft blur, a little low and transparent. */
@Composable
private fun Modifier.reveal(delayMillis: Int): Modifier {
    val t = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        delay(delayMillis.toLong())
        t.animateTo(1f, spring(dampingRatio = 1f, stiffness = 220f))
    }
    val v = t.value
    return graphicsLayer {
        alpha = v
        translationY = (1f - v) * 10.dp.toPx()
    }.then(if (Build.VERSION.SDK_INT >= 31 && v < 1f) Modifier.blur(((1f - v) * 12f).dp) else Modifier)
}

@Composable
private fun BadgeChip(text: String) {
    Surface(shape = CircleShape, color = Color.White.copy(alpha = 0.14f)) {
        Row(Modifier.padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(DesignR.drawable.ic_trophy), contentDescription = null, tint = Color.White, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(6.dp))
            Text(text, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium)
        }
    }
}

private data class PlateSpec(val lb: Double, val height: Float, val width: Float, val tone: Int)

private val plateSpecs = listOf(
    PlateSpec(45.0, 128f, 15f, 0), PlateSpec(35.0, 112f, 13f, 1), PlateSpec(25.0, 94f, 12f, 1),
    PlateSpec(10.0, 68f, 9f, 2), PlateSpec(5.0, 52f, 7f, 2), PlateSpec(2.5, 40f, 6f, 2),
)

/**
 * iOS `BarbellLoadView`: plates slide onto both sleeves in pairs, heaviest first, while the weight
 * under the bar counts up; then the bar pops up off the floor.
 */
@Composable
private fun BarbellLoad(totalLb: Double, plates: List<Double>) {
    val haptics = LocalHapticFeedback.current
    val accent = MaterialTheme.colorScheme.primary
    val tones = listOf(accent, accent.copy(alpha = 0.78f), Color(0xFF8E8E93))
    val progress = remember(plates) { plates.map { Animatable(0f) } }
    val lift = remember { Animatable(0f) }
    var shownLb by remember { mutableStateOf(BarbellPlates.BAR_LB) }
    LaunchedEffect(plates) {
        delay(350)
        plates.forEachIndexed { index, lb ->
            launch { progress[index].animateTo(1f, spring(dampingRatio = 0.7f, stiffness = 500f)) }
            shownLb += lb * 2
            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            delay(170)
        }
        delay(250)
        shownLb = totalLb
        lift.animateTo(1f, tween(220, easing = FastOutSlowInEasing))
        lift.animateTo(0.6f, spring(dampingRatio = 0.5f, stiffness = 300f))
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.semantics { contentDescription = "${totalLb.toInt()} lb on the bar" }) {
        Canvas(Modifier.width(300.dp).height(150.dp)) {
            val centerY = size.height / 2 - lift.value * 14.dp.toPx()
            val barColor = Color(0xFFB0B0B5)
            val sleeveLength = 92.dp.toPx()
            // Bar and sleeves.
            drawLine(barColor, Offset(sleeveLength, centerY), Offset(size.width - sleeveLength, centerY), 6.dp.toPx(), StrokeCap.Round)
            drawRoundRect(Color(0xFFD1D1D6), Offset(6.dp.toPx(), centerY - 5.dp.toPx()), Size(sleeveLength, 10.dp.toPx()), CornerRadius(2.dp.toPx()))
            drawRoundRect(Color(0xFFD1D1D6), Offset(size.width - sleeveLength - 6.dp.toPx(), centerY - 5.dp.toPx()), Size(sleeveLength, 10.dp.toPx()), CornerRadius(2.dp.toPx()))
            // Plates, innermost first, sliding in from the ends.
            var leftX = sleeveLength - 2.dp.toPx()
            var rightX = size.width - sleeveLength + 2.dp.toPx()
            plates.forEachIndexed { index, lb ->
                val spec = plateSpecs.firstOrNull { it.lb == lb } ?: plateSpecs[0]
                val w = spec.width.dp.toPx() * 0.85f
                val h = spec.height.dp.toPx() * 0.85f
                val p = progress[index].value
                val slide = (1f - p) * 60.dp.toPx()
                val color = tones[spec.tone].copy(alpha = tones[spec.tone].alpha * p.coerceIn(0f, 1f))
                leftX -= w + 1.dp.toPx()
                drawRoundRect(color, Offset(leftX - slide, centerY - h / 2), Size(w, h), CornerRadius(minOf(5.dp.toPx(), w / 2.4f)))
                drawRoundRect(color, Offset(rightX + slide, centerY - h / 2), Size(w, h), CornerRadius(minOf(5.dp.toPx(), w / 2.4f)))
                rightX += w + 1.dp.toPx()
            }
        }
        Text("${shownLb.toInt()} lb", color = Color.White.copy(alpha = 0.7f), fontWeight = FontWeight.Bold, fontSize = 17.sp)
    }
}

/** iOS `MedalStrikeView`: the disc springs up, its ring draws itself, and the trophy pops. */
@Composable
private fun MedalStrike() {
    val accent = MaterialTheme.colorScheme.primary
    val disc = remember { Animatable(0f) }
    val ring = remember { Animatable(0f) }
    val symbol = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        launch { disc.animateTo(1f, spring(dampingRatio = 0.55f, stiffness = 300f)) }
        delay(180)
        launch { ring.animateTo(1f, tween(450, easing = FastOutSlowInEasing)) }
        delay(250)
        symbol.animateTo(1f, spring(dampingRatio = 0.45f, stiffness = 400f))
    }
    Box(Modifier.size(150.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(140.dp).graphicsLayer { scaleX = disc.value; scaleY = disc.value }) {
            drawCircle(accent.copy(alpha = 0.22f))
            drawArc(
                accent,
                startAngle = -90f,
                sweepAngle = 360f * ring.value,
                useCenter = false,
                style = Stroke(width = 6.dp.toPx(), cap = StrokeCap.Round),
                topLeft = Offset(5.dp.toPx(), 5.dp.toPx()),
                size = Size(size.width - 10.dp.toPx(), size.height - 10.dp.toPx()),
            )
        }
        Icon(
            painterResource(DesignR.drawable.ic_trophy),
            contentDescription = null,
            tint = accent,
            modifier = Modifier.size(64.dp).graphicsLayer { scaleX = symbol.value; scaleY = symbol.value; alpha = symbol.value.coerceIn(0f, 1f) },
        )
    }
}

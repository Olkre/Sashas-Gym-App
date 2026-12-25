package space.sgym.feature.settings

import androidx.compose.foundation.layout.Spacer
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.luminance
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import space.sgym.core.model.BarbellPlates
import space.sgym.core.model.WeightUnit

/** Where a plate-milestone badge's bar rests, which also says which lift it is (iOS `StrengthBadgeSetting`). */
internal enum class StrengthBadgeSetting {
    BENCH, SQUAT_RACK, FLOOR, PRESS_RACK;

    companion object {
        fun of(lift: String?): StrengthBadgeSetting? = when (lift) {
            "bench" -> BENCH
            "squat" -> SQUAT_RACK
            "deadlift" -> FLOOR
            "overhead_press" -> PRESS_RACK
            else -> null
        }
    }
}

/** The plate calculator's plate colours and proportions (iOS `PlateArt`). */
internal object PlateArt {
    private val blue = Color(0xFF17408C)
    private val yellow = Color(0xFFE6AB2E)
    private val green = Color(0xFF1A6645)
    private val red = Color(0xFFAD2126)
    private val black = Color(0xFF333439)
    val steel = Color(0xFFB5B9BF)
    private val heights = listOf(1f, 1f, 1f, 0.8f, 0.64f, 0.5f, 0.43f)
    private val thicknesses = listOf(1f, 0.86f, 0.72f, 0.56f, 0.42f, 0.26f, 0.22f)

    fun rank(size: Double, unit: WeightUnit): Int {
        val sizes = BarbellPlates.sizes(unit)
        return sizes.indexOf(size).takeIf { it >= 0 } ?: (sizes.size - 1)
    }

    fun color(rank: Int, unit: WeightUnit): Color {
        val large = if (unit == WeightUnit.LB) listOf(blue, yellow, green, red) else listOf(red, blue, yellow, green)
        return if (rank < 4) large[max(0, rank)] else if (rank == 4) black else steel
    }

    fun height(rank: Int) = heights[rank.coerceIn(0, heights.lastIndex)]
    fun thickness(rank: Int) = thicknesses[rank.coerceIn(0, thicknesses.lastIndex)]
}

internal data class StrengthBadgePlate(val size: Double, val rank: Int, val rect: Rect, val loaded: Boolean)

/**
 * Front view of a loaded bar in its setting, in dp (iOS `StrengthBadgeLayout`). Plates get thinner,
 * never taller, so even six plates a side stay inside [width] × [height].
 */
internal class StrengthBadgeLayout(
    val setting: StrengthBadgeSetting,
    perSide: List<Double>,
    loaded: Int,
    val width: Float,
    val height: Float,
    unit: WeightUnit = WeightUnit.LB,
) {
    val floorY: Float
    val barY: Float
    val shaft: Rect
    val sleeves: List<Rect>
    val collars: List<Rect>
    val plates: List<StrengthBadgePlate>

    init {
        val w = width
        val h = height
        val ground = h - MARGIN
        val full: Float
        when (setting) {
            StrengthBadgeSetting.FLOOR -> {
                floorY = ground - max(2f, h * 0.06f)
                full = min(h * 0.8f, floorY - MARGIN)
                barY = floorY - full / 2
            }
            StrengthBadgeSetting.BENCH -> { floorY = ground; full = h * 0.6f; barY = h * 0.38f }
            StrengthBadgeSetting.SQUAT_RACK -> { floorY = ground; full = h * 0.56f; barY = h * 0.44f }
            StrengthBadgeSetting.PRESS_RACK -> { floorY = ground; full = h * 0.56f; barY = h * 0.4f }
        }
        val barThickness = max(1.2f, h * 0.045f)
        val sleeveThickness = max(1.8f, h * 0.075f)
        val halfGrip = w * 0.2f
        val collarWidth = max(1.2f, w * 0.018f)
        val collarHeight = max(4f, h * 0.17f)
        val sleeveStart = halfGrip + collarWidth
        val sleeveEnd = w / 2 - MARGIN
        shaft = Rect(w / 2 - halfGrip, barY - barThickness / 2, w / 2 + halfGrip, barY + barThickness / 2)
        sleeves = listOf(
            Rect(MARGIN, barY - sleeveThickness / 2, w / 2 - sleeveStart, barY + sleeveThickness / 2),
            Rect(w / 2 + sleeveStart, barY - sleeveThickness / 2, w - MARGIN, barY + sleeveThickness / 2),
        )
        collars = listOf(
            Rect(w / 2 - sleeveStart, barY - collarHeight / 2, w / 2 - halfGrip, barY + collarHeight / 2),
            Rect(w / 2 + halfGrip, barY - collarHeight / 2, w / 2 + sleeveStart, barY + collarHeight / 2),
        )
        val gap = 0.5f
        val ranks = perSide.map { PlateArt.rank(it, unit) }
        val thicknesses = ranks.sumOf { PlateArt.thickness(it).toDouble() }.toFloat()
        // Leave a sliver of sleeve past the outer plate.
        val room = sleeveEnd - sleeveStart - gap - 1.5f - gap * max(0, perSide.size - 1)
        val perThickness = if (thicknesses > 0) min(h * 0.12f, max(0f, room) / thicknesses) else 0f
        var x = sleeveStart + gap
        plates = perSide.flatMapIndexed { index, weight ->
            val rank = ranks[index]
            val plateWidth = max(0.8f, PlateArt.thickness(rank) * perThickness)
            val plateHeight = full * PlateArt.height(rank)
            val top = barY - plateHeight / 2
            val isLoaded = index < loaded
            val pair = listOf(
                StrengthBadgePlate(weight, rank, Rect(w / 2 - x - plateWidth, top, w / 2 - x, top + plateHeight), isLoaded),
                StrengthBadgePlate(weight, rank, Rect(w / 2 + x, top, w / 2 + x + plateWidth, top + plateHeight), isLoaded),
            )
            x += plateWidth + gap
            pair
        }
    }

    /** Everything drawn, for checking that nothing leaves the card. */
    val bounds: Rect
        get() = (sleeves + collars + plates.map { it.rect } + shaft).reduce { a, b ->
            Rect(min(a.left, b.left), min(a.top, b.top), max(a.right, b.right), max(a.bottom, b.bottom))
        }

    companion object {
        const val MARGIN = 1.5f
    }
}

/** "2 × 45 + 25 lb per side", for TalkBack; `null` for badges that aren't a barbell weight. */
internal fun strengthBadgePlateSummary(lift: String?, targetLb: Double): String? {
    if (StrengthBadgeSetting.of(lift) == null) return null
    val plates = BarbellPlates.perSide(targetLb, WeightUnit.LB)
    if (plates.isEmpty()) return null
    val groups = mutableListOf<Pair<Double, Int>>()
    for (plate in plates) {
        if (groups.lastOrNull()?.first == plate) groups[groups.lastIndex] = plate to groups.last().second + 1
        else groups += plate to 1
    }
    val text = groups.joinToString(" + ") { (size, count) ->
        val number = size.toString().removeSuffix(".0")
        if (count > 1) "$count × $number" else number
    }
    return "$text lb per side"
}

/**
 * A plate milestone's bar, plates and setting (iOS `StrengthBadgeArt`). Earned badges show the
 * plates in colour; unearned ones are grey, with plates already lifted filled and the rest outlined.
 */
@Composable
internal fun StrengthBadgeScene(
    setting: StrengthBadgeSetting,
    targetLb: Double,
    reachedLb: Double,
    earned: Boolean,
    modifier: Modifier = Modifier,
) {
    val plates = remember(targetLb) { BarbellPlates.perSide(targetLb, WeightUnit.LB) }
    val loaded = if (earned) plates.size else BarbellPlates.loadedCount(plates, BarbellPlates.BAR_LB, reachedLb)
    val onSurface = MaterialTheme.colorScheme.onSurface
    val dark = onSurface.luminance() > 0.5f
    Spacer(
        modifier.drawWithCache {
            val layout = StrengthBadgeLayout(setting, plates, loaded, size.width / density, size.height / density)
            onDrawBehind {
                scale(density, pivot = Offset.Zero) { drawScene(layout, earned, onSurface, dark) }
            }
        },
    )
}

private fun DrawScope.fill(color: Color, rect: Rect, radius: Float = 0.6f) =
    drawRoundRect(color, rect.topLeft, rect.size, CornerRadius(radius))

private fun DrawScope.drawScene(layout: StrengthBadgeLayout, earned: Boolean, onSurface: Color, dark: Boolean) {
    // The setting stays quiet so the plates carry the colour.
    val ink = onSurface.copy(alpha = if (earned) (if (dark) 0.24f else 0.18f) else 0.11f)
    val grey = onSurface.copy(alpha = 0.3f)
    drawSetting(layout, ink)

    val steel = if (earned) PlateArt.steel else grey
    fill(steel, layout.shaft, 0f)
    layout.sleeves.forEach { fill(steel, it) }
    val collarSteel = if (earned) Color(if (dark) 0xFF949494 else 0xFF808080) else grey
    layout.collars.forEach { fill(collarSteel, it, 0.5f) }

    val lifted = onSurface.copy(alpha = if (dark) 0.42f else 0.3f)
    for (plate in layout.plates) {
        val rect = plate.rect
        val radius = min(1.4f, rect.width / 2.2f)
        when {
            earned -> {
                fill(PlateArt.color(plate.rank, WeightUnit.LB), rect, radius)
                // A lit left edge and a shaded right edge read as a rubber rim.
                val outline = Path().apply { addRoundRect(RoundRect(rect, CornerRadius(radius))) }
                clipPath(outline) {
                    drawRect(Color.White.copy(alpha = 0.22f), rect.topLeft, Size(rect.width * 0.3f, rect.height))
                    drawRect(Color.Black.copy(alpha = 0.2f), Offset(rect.right - rect.width * 0.25f, rect.top), Size(rect.width * 0.25f, rect.height))
                }
            }
            plate.loaded -> fill(lifted, rect, radius)
            // Too thin for an outline to read; a faint fill stands in for one.
            rect.width < 2f -> fill(grey.copy(alpha = 0.14f), rect, radius)
            else -> drawRoundRect(
                grey,
                Offset(rect.left + 0.375f, rect.top + 0.375f),
                Size(rect.width - 0.75f, rect.height - 0.75f),
                CornerRadius(min(1.2f, rect.width / 2.2f)),
                style = Stroke(0.75f),
            )
        }
    }
}

private fun DrawScope.drawSetting(layout: StrengthBadgeLayout, ink: Color) {
    val w = layout.width
    val h = layout.height
    val margin = StrengthBadgeLayout.MARGIN
    val line = max(1.2f, w * 0.022f)
    fun box(left: Float, top: Float, width: Float, height: Float, radius: Float = 0.6f) =
        fill(ink, Rect(left, top, left + width, top + height), radius)
    fun post(x: Float, top: Float) = box(x - line / 2, top, line, layout.floorY - top)
    // The cup the bar sits in, just under it on the post.
    fun hook(x: Float, outward: Float) = box(min(x, x + outward), layout.shaft.bottom, abs(outward), max(1f, h * 0.035f), 0.4f)
    fun groundLine() = box(margin, layout.floorY - 0.8f, w - 2 * margin, 0.8f, 0.4f)

    when (layout.setting) {
        StrengthBadgeSetting.FLOOR -> {
            box(margin, layout.floorY, w - 2 * margin, h - margin - layout.floorY, 0.8f)
            box(w * 0.3f, layout.floorY - 0.6f, w * 0.4f, 0.6f, 0.3f)
        }
        StrengthBadgeSetting.BENCH -> {
            groundLine()
            for (x in listOf(w / 2 - w * 0.13f, w / 2 + w * 0.13f)) {
                post(x, layout.barY - h * 0.1f)
                hook(x, (if (x < w / 2) -1 else 1) * w * 0.035f)
            }
            // The bench seen end-on: pad, upright and foot.
            val padHeight = max(2.4f, h * 0.085f)
            val padTop = h * 0.7f
            box(w / 2 - w * 0.1f, padTop, w * 0.2f, padHeight, padHeight / 2.5f)
            box(w / 2 - line / 2, padTop + padHeight, line, layout.floorY - padTop - padHeight)
            box(w / 2 - w * 0.08f, layout.floorY - line, w * 0.16f, line, 0.5f)
        }
        StrengthBadgeSetting.SQUAT_RACK -> {
            groundLine()
            val left = w / 2 - w * 0.15f
            val right = w / 2 + w * 0.15f
            for (x in listOf(left, right)) {
                post(x, margin)
                hook(x, (if (x < w / 2) 1 else -1) * w * 0.035f)
            }
            // A closed frame: top crossmember and base.
            box(left - line / 2, margin, right - left + line, line)
            box(left - line / 2, layout.floorY - line, right - left + line, line)
        }
        StrengthBadgeSetting.PRESS_RACK -> {
            groundLine()
            for (x in listOf(w / 2 - w * 0.15f, w / 2 + w * 0.15f)) {
                post(x, layout.barY - h * 0.16f)
                hook(x, (if (x < w / 2) 1 else -1) * w * 0.035f)
                box(x - w * 0.05f, layout.floorY - line, w * 0.1f, line, 0.5f)
            }
        }
    }
}

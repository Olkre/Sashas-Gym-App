package space.sgym.core.designsystem.bodymap

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathHitTester
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import kotlin.math.min
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.MuscleUsageDisplay
import space.sgym.core.model.WeeklyTarget

internal class BodyMapViewport {
    var zoom by mutableFloatStateOf(1f)
        private set
    var offset by mutableStateOf(Offset.Zero)
        private set
    private var size = Size.Zero

    fun resize(size: Size) {
        this.size = size
        offset = bounded(offset)
    }

    fun toggle(at: Offset = size.center) {
        transform(at, if (zoom > 1f) 1f / zoom else 2f, Offset.Zero)
    }

    fun transform(at: Offset, zoomChange: Float, pan: Offset) {
        val previousZoom = zoom
        zoom = (zoom * zoomChange).coerceIn(1f, 4f)
        val anchor = (if (at == Offset.Unspecified) size.center else at) - size.center
        offset = bounded(anchor + (offset - anchor) * (zoom / previousZoom) + pan)
    }

    private fun bounded(value: Offset): Offset {
        val limit = size.center * (zoom - 1f)
        return Offset(value.x.coerceIn(-limit.x, limit.x), value.y.coerceIn(-limit.y, limit.y))
    }
}

@Composable
internal fun BodyMap(
    items: List<MuscleUsageDisplay>,
    modifier: Modifier = Modifier,
    gender: BodyMapGender,
    weeklyTargets: List<WeeklyTarget>?,
    selectedMuscleId: Int?,
    viewport: BodyMapViewport?,
    revealKey: String? = null,
    onMuscleClick: (Int?) -> Unit,
) {
    val isDark = isSystemInDarkTheme()
    val svgData = remember(gender) { BodyMapRegistry.dataFor(gender) }
    val bodyColor = BodyMapColors.bodyColor(isDark)
    val selectionColor = MaterialTheme.colorScheme.onSurface
    val accentColor = MaterialTheme.colorScheme.primary
    val selected by rememberUpdatedState(selectedMuscleId)
    val onSelect by rememberUpdatedState(onMuscleClick)
    val parts = remember(svgData) {
        svgData.musclePaths.toSortedMap().flatMap { (id, paths) ->
            val bounds = paths.map { it.getBounds() }
            paths.zip(bounds) { path, rect ->
                val middle = svgData.bounds.width / 2
                val stagger = bounds.count {
                    it.center.y < rect.center.y - 1 && (it.center.x < middle) == (rect.center.x < middle)
                }
                val delay = ((revealDelays[id] ?: 0) + min(210, stagger * 30)).coerceAtMost(700)
                MusclePart(id, path, rect, delay * revealTimeScale)
            }
        }
    }
    val hitRegions = remember(parts) {
        parts.sortedBy { it.bounds.width * it.bounds.height }.map { it.id to PathHitTester(it.path) }
    }
    val transform = rememberTransformableState { centroid, zoom, pan, _ ->
        viewport?.transform(centroid, zoom, pan)
    }
    val colors = remember(items, weeklyTargets, isDark, accentColor, gender) {
        svgData.musclePaths.keys.associateWith { id ->
            val targets = if (gender == BodyMapGender.FEMALE && id == 1) {
                weeklyTargets?.map { if (it.name.equals("Chest", ignoreCase = true)) it.copy(targetSets = it.targetSets * 2) else it }
            } else weeklyTargets
            BodyMapColors.colorForMuscle(id, items, targets, isDark, accentColor)
        }
    }
    var displayedKey by remember(svgData) { mutableStateOf(revealKey) }
    var displayedColors by remember(svgData) { mutableStateOf(colors) }
    var revealFrom by remember(svgData) { mutableStateOf<List<MuscleFrame>?>(null) }
    var elapsed by remember(svgData) { mutableFloatStateOf(revealDuration.toFloat()) }
    LaunchedEffect(svgData, revealKey, colors) {
        val shouldReveal = revealKey != null && displayedKey != null && revealKey != displayedKey
        val previousFrames = revealFrom
        revealFrom = if (shouldReveal) {
            parts.mapIndexed { index, part ->
                val color = displayedColors.getValue(part.id)
                previousFrames?.let { part.frame(it[index], color, elapsed) } ?: MuscleFrame(color)
            }
        } else null
        displayedKey = revealKey
        displayedColors = colors
        if (shouldReveal) {
            elapsed = 0f
            animate(0f, revealDuration.toFloat(), animationSpec = tween(revealDuration, easing = LinearEasing)) { value, _ ->
                elapsed = value
            }
            revealFrom = null
        }
    }

    Canvas(
        modifier = modifier.fillMaxSize().clipToBounds()
            .semantics { contentDescription = "Front and back muscle activation" }
            .then(
                if (viewport == null) Modifier
                else Modifier
                    .onSizeChanged { viewport.resize(it.toSize()) }
                    .transformable(transform, canPan = { viewport.zoom > 1f }),
            )
            .pointerInput(svgData, viewport) {
                detectTapGestures(
                    onDoubleTap = viewport?.let { { point -> it.toggle(point) } },
                    onTap = { point ->
                        val canvasSize = size.toSize()
                        val scale = fitScale(canvasSize, svgData.bounds) * (viewport?.zoom ?: 1f)
                        val origin = canvasSize.center + (viewport?.offset ?: Offset.Zero) - svgData.bounds.center * scale
                        val anatomyPoint = (point - origin) / scale
                        val hit = hitRegions.firstOrNull { (_, path) -> anatomyPoint in path }?.first
                        onSelect(hit?.takeUnless { it == selected })
                    },
                )
            },
    ) {
        val scale = fitScale(size, svgData.bounds) * (viewport?.zoom ?: 1f)
        val origin = size.center + (viewport?.offset ?: Offset.Zero) - svgData.bounds.center * scale
        drawIntoCanvas { canvas ->
            canvas.save()
            canvas.translate(origin.x, origin.y)
            canvas.scale(scale, scale)
            for (path in svgData.heads) drawPath(path, color = bodyColor)
            val from = revealFrom
            val time = elapsed
            val fills = if (revealKey == null) colors else displayedColors
            for ((index, part) in parts.withIndex()) {
                val fill = fills.getValue(part.id)
                if (from == null) {
                    drawPath(part.path, color = fill)
                } else {
                    val frame = part.frame(from[index], fill, time)
                    canvas.save()
                    val center = part.bounds.center
                    canvas.translate(center.x, center.y)
                    canvas.scale(frame.scale, frame.scale)
                    canvas.translate(-center.x, -center.y)
                    drawPath(part.path, color = frame.color, alpha = frame.opacity)
                    canvas.restore()
                }
            }
            for (path in svgData.musclePaths[selectedMuscleId].orEmpty()) {
                drawPath(path, color = selectionColor, style = Stroke(width = 1.dp.toPx() / scale))
            }
            canvas.restore()
        }
    }
}

// Match the order, timing, and poses of the iOS muscle reveal.
private val revealDelays = mapOf(
    1 to 260, 2 to 70, 3 to 190, 4 to 120, 5 to 140, 6 to 220,
    7 to 240, 8 to 160, 9 to 260, 10 to 280, 11 to 300, 12 to 450,
    13 to 420, 14 to 380, 15 to 180, 16 to 520, 17 to 390, 18 to 80,
)
private const val revealDuration = 1040
private const val revealTimeScale = 1.04f / 1.26f
private val revealKeyTimes = floatArrayOf(0f, 0.28f, 0.58f, 0.78f, 1f)
private val revealScales = floatArrayOf(1f, 0.6f, 1.07f, 0.984f, 1f)
private val revealOpacities = floatArrayOf(1f, 0.6f, 0.93f, 0.984f, 1f)
private val revealColorMix = floatArrayOf(0f, 0.3f, 0.75f, 0.94f, 1f)

private data class MuscleFrame(val color: Color, val scale: Float = 1f, val opacity: Float = 1f)

private data class MusclePart(val id: Int, val path: Path, val bounds: Rect, val delay: Float) {
    fun frame(from: MuscleFrame, to: Color, elapsed: Float): MuscleFrame {
        val progress = (elapsed - delay) / (560f * revealTimeScale)
        if (progress <= 0f) return from
        if (progress >= 1f) return MuscleFrame(to)
        val end = revealKeyTimes.indexOfFirst { it > progress }
        val start = end - 1
        val fraction = (progress - revealKeyTimes[start]) / (revealKeyTimes[end] - revealKeyTimes[start])
        fun interpolate(values: FloatArray, initial: Float = values[0]): Float {
            val a = if (start == 0) initial else values[start]
            return a + (values[end] - a) * fraction
        }
        return MuscleFrame(
            color = lerp(from.color, to, interpolate(revealColorMix)),
            scale = interpolate(revealScales, from.scale),
            opacity = interpolate(revealOpacities, from.opacity),
        )
    }
}

private fun fitScale(view: Size, anatomy: Size): Float =
    min(view.width / anatomy.width, view.height / anatomy.height) * 0.94f

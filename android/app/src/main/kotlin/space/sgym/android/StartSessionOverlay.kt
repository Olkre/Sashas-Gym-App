package space.sgym.android

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Color as AndroidColor
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import space.sgym.feature.home.HomeWorkoutStart
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

internal class StartSessionTransition(val home: ImageBitmap, val request: HomeWorkoutStart)

private const val SWEEP_SECONDS = 1.4f
private const val FORM_AT = 0.58f
private const val FORM_SECONDS = 0.55f
private const val STREAK_SECONDS = 3.75f
private const val BURN_SECONDS = 0.95f
private val SweepEasing = CubicBezierEasing(0.32f, 0f, 0.2f, 1f)
private val DismissFill = Brush.horizontalGradient(listOf(Color(0xFFFFD140), Color(0xFFFF6114)))

@Composable
internal fun StartSessionOverlay(
    transition: StartSessionTransition,
    workoutReady: Boolean,
    onFinished: () -> Unit,
) {
    val streak = transition.request.streak?.takeIf { it.second > 0 }
    val caption = streak?.let {
        if (it.second == 1) stringResource(R.string.start_streak_day) else stringResource(R.string.start_streak_days)
    }
    val context = LocalContext.current
    val hardwareAccelerated = LocalView.current.isHardwareAccelerated
    val renderer = remember(transition, caption, hardwareAccelerated) {
        SessionFireRenderer.create(context, transition.home, streak, caption, hardwareAccelerated)
    }
    val ready by rememberUpdatedState(workoutReady)
    val finish by rememberUpdatedState(onFinished)
    var waiting by remember { mutableFloatStateOf(0f) }
    var sweep by remember { mutableFloatStateOf(-1f) }
    val settleAt = FORM_AT + FORM_SECONDS
    val expiresAt = settleAt + STREAK_SECONDS
    var dismissAt by remember { mutableFloatStateOf(expiresAt) }
    val top = WindowInsets.statusBars.getTop(LocalDensity.current)
    val formed by remember { derivedStateOf { streak != null && sweep >= settleAt && sweep < dismissAt } }
    val blockTouches by remember { derivedStateOf { sweep < FORM_AT } }
    val haptics = LocalHapticFeedback.current

    LaunchedEffect(formed) {
        if (formed) haptics.performHapticFeedback(HapticFeedbackType.Confirm)
    }

    LaunchedEffect(transition) {
        val start = withFrameNanos { it }
        var reveal: Long? = null
        while (true) {
            val now = withFrameNanos { it }
            if (ready && reveal == null) reveal = now
            waiting = (now - start) / 1_000_000_000f
            // Leave Home intact until the new destination has had a frame to draw.
            sweep = reveal?.let { (now - it) / 1_000_000_000f - 0.03f } ?: -1f
            val end = if (streak == null) SWEEP_SECONDS else dismissAt + BURN_SECONDS
            if ((!ready && waiting >= 4f) || sweep >= end) break
        }
        finish()
    }

    Box(Modifier.fillMaxSize()) {
        Canvas(Modifier.fillMaxSize()) {
            val progress = SweepEasing.transform((sweep / SWEEP_SECONDS).coerceIn(0f, 1f))
            val height = size.height / density
            val width = size.width / density
            val radius = height * 0.34f
            val rimAbove = -radius * 0.08f - 18f
            val stretching = if (streak == null || sweep < FORM_AT) 0f else {
                (1f - exp(-5f * (sweep - FORM_AT))) * exp(-6f * (sweep - dismissAt).coerceAtLeast(0f))
            }
            val clearance = if (streak == null) 65f else 65f * ramp(sweep, dismissAt, dismissAt + 0.45f)
            val rim = height + 16f + (rimAbove - clearance - height - 16f) * progress
            val tail = 52f + (height * 0.34f - rimAbove - 52f) * stretching
            val opacity = ramp(waiting, 0f, 0.12f)
            renderer.drawWave(this, transition.home, width, rim, radius, tail, opacity, waiting, sweep >= 0f)

            if (streak != null && caption != null && sweep >= FORM_AT) {
                val age = sweep - FORM_AT
                val burn = if (sweep >= dismissAt) sweep - dismissAt else -1f
                val travel = SweepEasing.transform(ramp(sweep, 0f, 0.91f))
                val startY = transition.request.originY.takeIf { it > 0f } ?: size.height - 100.dp.toPx()
                val restY = top + 66.dp.toPx()
                val centerY = startY + (restY - startY) * travel
                renderer.drawBadge(this, streak, caption, centerY, waiting, age, burn)
            }
        }

        // Intercept accidental taps while Home is frozen and the workout enters.
        if (blockTouches) {
            Box(Modifier.fillMaxSize().pointerInput(Unit) {
                awaitPointerEventScope {
                    while (true) {
                        awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() }
                    }
                }
            })
        }

        if (formed && streak != null) {
            val dismiss = { dismissAt = sweep }
            val topInset = with(LocalDensity.current) { top.toDp() }
            Box(
                Modifier.align(Alignment.TopCenter).offset(y = topInset + 12.dp)
                    .width(136.dp).height(115.dp)
                    .clickable(role = Role.Button, onClick = dismiss)
                    .semantics { contentDescription = "${streak.second} $caption" }
                    .pointerInput(Unit) {
                        var horizontal = 0f
                        var vertical = 0f
                        detectDragGestures(
                            onDragStart = { horizontal = 0f; vertical = 0f },
                            onDragEnd = {
                                if (vertical < -24.dp.toPx() || abs(horizontal) > 70.dp.toPx()) dismiss()
                            },
                        ) { change, delta ->
                            change.consume()
                            horizontal += delta.x
                            vertical += delta.y
                        }
                    },
            )
            Box(
                Modifier.align(Alignment.TopEnd).padding(top = topInset, end = 16.dp)
                    .height(44.dp).clip(CircleShape)
                    .background(MaterialTheme.colorScheme.surface)
                    .clickable(role = Role.Button, onClick = dismiss),
                contentAlignment = Alignment.CenterStart,
            ) {
                Box(
                    Modifier.matchParentSize().clip(CircleShape),
                ) {
                    Box(
                        Modifier.fillMaxWidth().height(44.dp).graphicsLayer {
                            transformOrigin = TransformOrigin(0f, 0.5f)
                            scaleX = ((expiresAt - sweep) / STREAK_SECONDS).coerceIn(0f, 1f)
                        }.background(DismissFill, alpha = 0.5f),
                    )
                }
                Text(stringResource(R.string.dismiss_start_streak), Modifier.padding(horizontal = 14.dp))
            }
        }
    }
}

private fun ramp(value: Float, from: Float, to: Float) = ((value - from) / (to - from)).coerceIn(0f, 1f)

private open class SessionFireRenderer {
    protected val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    open fun drawWave(
        scope: DrawScope, home: ImageBitmap, width: Float, rim: Float, radius: Float, tail: Float,
        opacity: Float, seconds: Float, ready: Boolean,
    ) = with(scope) {
        val pixels = IntSize(size.width.roundToInt(), size.height.roundToInt())
        // Android 10–12 use the same arc and timing with layered flame contours.
        val edge = Path()
        val samples = (width / 4).roundToInt().coerceAtLeast(2)
        fun contour(path: Path, bias: Float, flicker: Float) {
            for (index in 0..samples) {
                val x = width * index / samples
                val arc = (x - width * 0.5f) / (width * 1.35f)
                val noise = sin(x * .10f + seconds * 8f) * 5f + sin(x * .22f - seconds * 13f) * 3f
                val y = (rim + radius * (1f - sqrt(1f - arc * arc)) + noise * flicker + bias) * density
                if (index == 0) path.moveTo(0f, y) else path.lineTo(x * density, y)
            }
        }
        contour(edge, 0f, 1f)
        edge.lineTo(size.width, 0f)
        edge.lineTo(0f, 0f)
        edge.close()
        if (ready) clipPath(edge) { drawImage(home, dstSize = pixels) } else drawImage(home, dstSize = pixels)
        listOf(
            Triple(Color(0xFFF32D0B), -9f, tail),
            Triple(Color(0xFFFF6416), -12f, tail * .58f),
            Triple(Color(0xFFFFB748), -8f, tail * .29f),
            Triple(Color(0xFFFFE6A0), -3f, tail * .08f),
        ).forEach { (color, tip, length) ->
            val band = Path()
            contour(band, tip, 1.8f)
            val end = (rim + length) * density
            band.lineTo(size.width, end)
            band.lineTo(0f, end)
            band.close()
            drawPath(
                band,
                Brush.verticalGradient(
                    listOf(color, color, color.copy(alpha = 0f)),
                    startY = (rim + tip) * density,
                    endY = end.coerceAtLeast((rim + tip + 1f) * density),
                ),
                alpha = opacity,
            )
        }
    }

    open fun drawBadge(
        scope: DrawScope, streak: Pair<Int, Int>, caption: String, centerY: Float,
        seconds: Float, age: Float, burn: Float,
    ) = with(scope) {
        val canvas = drawContext.canvas.nativeCanvas
        val scale = badgeScale()
        val alpha = ramp(age, 0f, FORM_SECONDS) * (1f - ramp(burn, 0f, BURN_SECONDS))
        val count = if (age < FORM_SECONDS * 0.85f) streak.first else streak.second
        canvas.save()
        canvas.translate(size.width / 2f, centerY)
        canvas.scale(scale, scale)
        paint.shader = null
        paint.alpha = (alpha * 255).roundToInt()
        drawLetters(canvas, paint, count.toString(), caption, stencil = false)
        canvas.restore()
        paint.alpha = 255
    }

    companion object {
        fun create(
            context: Context, home: ImageBitmap, streak: Pair<Int, Int>?, caption: String?,
            hardwareAccelerated: Boolean,
        ): SessionFireRenderer {
            if (Build.VERSION.SDK_INT >= 33 && hardwareAccelerated) {
                return try {
                    ShaderSessionFireRenderer(context, home, streak, caption)
                } catch (error: IllegalArgumentException) {
                    android.util.Log.w("StartSessionOverlay", "Could not load session fire shaders", error)
                    SessionFireRenderer()
                }
            }
            return SessionFireRenderer()
        }
    }
}

private const val BADGE_WIDTH = 276
private const val BADGE_HEIGHT = 194
private const val STENCIL_SCALE = 2

private fun DrawScope.badgeScale() = minOf(density, size.width / BADGE_WIDTH)

private val StreakTypeface = Typeface.create(Typeface.create("sans-serif", Typeface.NORMAL), 900, false)
private val StreakGradient = LinearGradient(
    0f, -55f, 0f, 58f, intArrayOf(0xFFFFDE56.toInt(), 0xFFFFA019.toInt(), 0xFFD62808.toInt()),
    null, Shader.TileMode.CLAMP,
)

private fun drawLetters(canvas: AndroidCanvas, paint: Paint, count: String, caption: String, stencil: Boolean) {
    val opacity = paint.alpha
    canvas.save()
    canvas.skew(-0.12f, 0f)
    paint.textAlign = Paint.Align.CENTER
    paint.strokeJoin = Paint.Join.ROUND
    paint.strokeWidth = 13f
    fun draw(drop: Float) {
        paint.typeface = StreakTypeface
        paint.fontFeatureSettings = "tnum"
        paint.textSize = 104f
        canvas.drawText(count, 0f, 25f + drop, paint)
        paint.textSize = 34f
        canvas.drawText(caption, 0f, 59f + drop, paint)
    }
    paint.style = Paint.Style.FILL_AND_STROKE
    paint.color = if (stencil) AndroidColor.BLUE else 0xFF25100A.toInt()
    paint.alpha = opacity
    draw(6f)
    paint.color = if (stencil) AndroidColor.CYAN else 0xFFFFFAED.toInt()
    paint.alpha = opacity
    draw(0f)
    paint.style = Paint.Style.FILL
    paint.color = AndroidColor.WHITE
    paint.alpha = opacity
    if (!stencil) paint.shader = StreakGradient
    draw(0f)
    paint.shader = null
    canvas.restore()
}

@RequiresApi(33)
private class ShaderSessionFireRenderer(
    context: Context, home: ImageBitmap, streak: Pair<Int, Int>?, caption: String?,
) : SessionFireRenderer() {
    private val wave = shader(context, R.raw.start_session_wave).apply {
        setInputShader("home", BitmapShader(home.asAndroidBitmap(), Shader.TileMode.CLAMP, Shader.TileMode.CLAMP))
    }
    private val badge = if (streak != null && caption != null) shader(context, R.raw.start_session_streak).apply {
        val before = makeStencil(streak.first, caption)
        val after = if (streak.first == streak.second) before else makeStencil(streak.second, caption)
        setInputBuffer("before", stencilSampler(before))
        setInputBuffer("after", stencilSampler(after))
        setFloatUniform("numbers", 0f, 14f / BADGE_HEIGHT, 1f, 122f / BADGE_HEIGHT)
        setFloatUniform("density", 1f)
    } else null

    override fun drawWave(
        scope: DrawScope, home: ImageBitmap, width: Float, rim: Float, radius: Float, tail: Float,
        opacity: Float, seconds: Float, ready: Boolean,
    ) = with(scope) {
        wave.setFloatUniform("density", density)
        wave.setFloatUniform("view", width, size.height / density, seconds, if (ready) 1f else 0f)
        wave.setFloatUniform("dome", width * 0.5f, rim, width * 1.35f, radius)
        wave.setFloatUniform("look", tail, opacity, 0f, 0f)
        wave.setFloatUniform("warp", 13f, 2.5f, 0f, 0f)
        paint.shader = wave
        drawContext.canvas.nativeCanvas.drawRect(0f, 0f, size.width, size.height, paint)
        paint.shader = null
    }

    override fun drawBadge(
        scope: DrawScope, streak: Pair<Int, Int>, caption: String, centerY: Float,
        seconds: Float, age: Float, burn: Float,
    ) = with(scope) {
        val fire = badge ?: return@with
        val scale = badgeScale()
        val canvas = drawContext.canvas.nativeCanvas
        fire.setFloatUniform("view", BADGE_WIDTH.toFloat(), BADGE_HEIGHT.toFloat(), seconds, ramp(age, 0.385f, 1.15f))
        fire.setFloatUniform("phase", age, burn, 0f, 0f)
        canvas.save()
        canvas.translate((size.width - BADGE_WIDTH * scale) / 2f, centerY - BADGE_HEIGHT * scale / 2f)
        canvas.scale(scale, scale)
        paint.shader = fire
        canvas.drawRect(0f, 0f, BADGE_WIDTH.toFloat(), BADGE_HEIGHT.toFloat(), paint)
        paint.shader = null
        canvas.restore()
    }

    private fun shader(context: Context, resource: Int) =
        RuntimeShader(context.resources.openRawResource(resource).bufferedReader().use { it.readText() })

    private fun stencilSampler(bitmap: Bitmap) =
        BitmapShader(bitmap, Shader.TileMode.DECAL, Shader.TileMode.DECAL).apply {
            setFilterMode(BitmapShader.FILTER_MODE_LINEAR)
            setLocalMatrix(Matrix().apply { setScale(1f / STENCIL_SCALE, 1f / STENCIL_SCALE) })
        }

    private fun makeStencil(count: Int, caption: String): Bitmap =
        Bitmap.createBitmap(BADGE_WIDTH * STENCIL_SCALE, BADGE_HEIGHT * STENCIL_SCALE, Bitmap.Config.ARGB_8888)
            .also { bitmap ->
                val canvas = AndroidCanvas(bitmap)
                canvas.scale(STENCIL_SCALE.toFloat(), STENCIL_SCALE.toFloat())
                canvas.translate(BADGE_WIDTH / 2f, BADGE_HEIGHT / 2f)
                drawLetters(canvas, Paint(Paint.ANTI_ALIAS_FLAG), count.toString(), caption, stencil = true)
            }
}

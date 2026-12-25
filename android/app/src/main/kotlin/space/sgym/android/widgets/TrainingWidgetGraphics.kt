package space.sgym.android.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.ColorUtils
import java.time.LocalDate
import java.time.format.TextStyle
import kotlin.math.roundToInt
import org.json.JSONObject
import space.sgym.android.R
import space.sgym.core.designsystem.DefaultAccent
import space.sgym.core.model.WeeklyTarget

internal class TrainingWidgetGraphics(context: Context, private val accent: Color, dark: Boolean) {
    private val accentFill = accent.toArgb()
    private val surface = context.getColor(R.color.training_widget_surface)
    private val secondary = context.getColor(R.color.training_widget_secondary)
    private val faint = ColorUtils.blendARGB(secondary, surface, 0.42f)
    private val track = if (dark) 0xFF414248.toInt() else 0xFFE7E8EB.toInt()
    private val locale = context.resources.configuration.locales[0]
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    }
    val accentText: Int = listOf(
        accentFill,
        ColorUtils.blendARGB(accentFill, if (dark) AndroidColor.WHITE else AndroidColor.BLACK, 0.28f),
        secondary,
    ).firstOrNull { ColorUtils.calculateContrast(it, surface) >= 4.5 } ?: secondary

    fun month(today: LocalDate, days: JSONObject): Bitmap {
        val first = today.withDayOfMonth(1)
        val start = first.trainingWeekStart()
        val offset = first.dayOfWeek.value % 7
        val rows = (offset + today.lengthOfMonth() + 6) / 7
        val cell = 40
        val headerHeight = 24
        val bitmap = Bitmap.createBitmap(7 * cell, headerHeight + rows * cell, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        for (column in 0..6) {
            val name = start.plusDays(column.toLong()).dayOfWeek.getDisplayName(TextStyle.NARROW_STANDALONE, locale)
            canvas.label(name, (column + 0.5f) * cell, headerHeight / 2f, size = 15f, color = secondary)
        }
        for (day in 1..today.lengthOfMonth()) {
            val date = first.withDayOfMonth(day)
            val slot = offset + day - 1
            val x = (slot % 7 + 0.5f) * cell
            val y = headerHeight + (slot / 7 + 0.5f) * cell
            val trained = days.optInt(date.toString()) > 0
            if (trained || date == today) canvas.dayMarker(x, y, 17f, trained, date == today)
            val textColor = when {
                trained -> if (ColorUtils.calculateContrast(AndroidColor.WHITE, accentFill) >= 4.5) AndroidColor.WHITE else AndroidColor.BLACK
                date > today -> faint
                else -> secondary
            }
            canvas.label(String.format(locale, "%d", day), x, y, size = 18f, color = textColor)
        }
        return bitmap
    }

    fun week(today: LocalDate, days: JSONObject): Bitmap {
        val start = today.trainingWeekStart()
        val bitmap = Bitmap.createBitmap(210, 52, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        for (column in 0..6) {
            val date = start.plusDays(column.toLong())
            val x = (column + 0.5f) * 30f
            val trained = days.optInt(date.toString()) > 0
            canvas.dayMarker(x, 14f, 10f, trained, date == today)
            canvas.label(date.dayOfWeek.getDisplayName(TextStyle.NARROW_STANDALONE, locale), x, 40f, size = 17f, color = secondary)
        }
        return bitmap
    }

    fun progress(target: WeeklyTarget): Bitmap {
        val width = 216
        val height = 14
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val segments = target.targetSets.coerceIn(1, 12)
        val filled = if (segments == target.targetSets) target.currentSets.coerceIn(0, segments)
        else (target.progress * segments).roundToInt()
        val progressColor = when {
            accent != DefaultAccent -> accent
            target.progress >= 1f -> DefaultAccent
            target.progress < 0.33f -> Color(0xFFF38B32)
            target.progress < 0.55f -> Color(0xFF9C62DA)
            target.progress < 0.8f -> Color(0xFF4383ED)
            else -> Color(0xFF32B5CE)
        }
        val gap = 4f
        val segmentWidth = (width - gap * (segments - 1)) / segments
        repeat(segments) { index ->
            val left = index * (segmentWidth + gap)
            val shade = ((index - filled + 3).coerceAtLeast(0) * 0.1f)
            paint.color = if (index < filled) lerp(progressColor, Color.Black, shade).toArgb() else track
            canvas.drawRoundRect(left, 0f, left + segmentWidth, height.toFloat(), 4f, 4f, paint)
        }
        return bitmap
    }

    private fun Canvas.dayMarker(x: Float, y: Float, radius: Float, trained: Boolean, today: Boolean) {
        paint.color = if (trained || today) accentFill else track
        paint.style = if (today && !trained) Paint.Style.STROKE else Paint.Style.FILL
        paint.strokeWidth = 2.5f
        drawCircle(x, y, radius, paint)
        paint.style = Paint.Style.FILL
    }

    private fun Canvas.label(label: String, x: Float, y: Float, size: Float, color: Int) {
        paint.color = color
        paint.textSize = size
        drawText(label, x, y - (paint.ascent() + paint.descent()) / 2, paint)
    }
}

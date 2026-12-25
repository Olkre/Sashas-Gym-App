package space.sgym.core.designsystem.bodymap

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.toArgb
import kotlin.math.ceil
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.MuscleMapResolver
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeeklyTarget

/** Renders the shared anatomy for surfaces that cannot host Compose, such as home-screen widgets. */
fun renderBodyMapBitmap(
    muscles: List<MuscleUsageItem>,
    targets: List<WeeklyTarget>,
    gender: BodyMapGender,
    dark: Boolean,
    accent: Color,
    height: Int,
): Bitmap {
    val anatomy = BodyMapRegistry.dataFor(gender)
    val scale = height / anatomy.bounds.height
    val width = ceil(anatomy.bounds.width * scale).toInt()
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.scale(scale, scale)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.color = BodyMapColors.bodyColor(dark).toArgb()
    anatomy.heads.forEach { canvas.drawPath(it.asAndroidPath(), paint) }

    val items = MuscleMapResolver.resolveDisplayItems(muscles)
    val displayItems = if (gender == BodyMapGender.FEMALE) {
        // The female artwork has a single chest region.
        val chest = items.filter { it.id == 1 || it.id == 2 }
        items.filterNot { it.id == 1 || it.id == 2 } + chest.take(1).map {
            it.copy(id = 1, sets = chest.sumOf { item -> item.sets }, activity = chest.sumOf { item -> item.activity })
        }
    } else items
    val displayTargets = if (gender == BodyMapGender.FEMALE) {
        targets.map { if (it.name.equals("Chest", ignoreCase = true)) it.copy(targetSets = it.targetSets * 2) else it }
    } else targets

    anatomy.musclePaths.forEach { (id, paths) ->
        paint.color = BodyMapColors.colorForMuscle(id, displayItems, displayTargets.ifEmpty { null }, dark, accent).toArgb()
        paths.forEach { canvas.drawPath(it.asAndroidPath(), paint) }
    }
    return bitmap
}

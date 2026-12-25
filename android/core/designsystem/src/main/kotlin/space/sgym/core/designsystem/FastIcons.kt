package space.sgym.core.designsystem

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin

/** Tintable glyphs for Fast Gym, including the traced SVGs shared with the web app. */
object FastIcons {
    val ArrowUp: ImageVector get() = GeneratedAppIcons.ArrowUp
    val ArrowDown: ImageVector get() = GeneratedAppIcons.ArrowDown
    val Backspace: ImageVector get() = GeneratedAppIcons.Backspace
    val Bed: ImageVector get() = GeneratedAppIcons.Bed
    val Clock: ImageVector get() = GeneratedAppIcons.Clock
    val Layers: ImageVector get() = GeneratedAppIcons.Layers
    val Note: ImageVector get() = GeneratedAppIcons.Note
    val PersonAdd: ImageVector get() = GeneratedAppIcons.PersonAdd
    val Ruler: ImageVector get() = GeneratedAppIcons.Ruler
    val Trophy: ImageVector get() = GeneratedAppIcons.Trophy

    val Bolt: ImageVector get() = GeneratedAppIcons.Bolt
    val Coach: ImageVector get() = GeneratedAppIcons.Coach
    val FinishFlag: ImageVector get() = GeneratedAppIcons.FinishFlag
    val Heart: ImageVector get() = GeneratedAppIcons.Heart
    val Minus: ImageVector get() = GeneratedAppIcons.Minus
    val Photo: ImageVector get() = GeneratedAppIcons.Photo
    val PlayCircle: ImageVector get() = GeneratedAppIcons.PlayCircle
    val Profile: ImageVector get() = GeneratedAppIcons.Profile
    val StopCircle: ImageVector get() = GeneratedAppIcons.StopCircle
    val Training: ImageVector get() = GeneratedAppIcons.Training

    /** sparkles: a large four-point star with two small ones. */
    val Sparkles: ImageVector get() = GeneratedAppIcons.Sparkles

    /** sparkle: one four-point star. */
    val Sparkle: ImageVector by lazy { icon("Sparkle") { fill(star4(12f, 12f, 9.5f)) } }

    /** doc.on.doc: a page with a second one peeking out behind it. */
    val Copy: ImageVector get() = GeneratedAppIcons.Copy

    val Xmark: ImageVector get() = GeneratedAppIcons.Close
    val Plus: ImageVector get() = GeneratedAppIcons.Plus
    val Checkmark: ImageVector get() = GeneratedAppIcons.Check

    val ChevronLeft: ImageVector get() = GeneratedAppIcons.Previous
    val ChevronRight: ImageVector get() = GeneratedAppIcons.Next
    val ChevronDown: ImageVector get() = GeneratedAppIcons.Expand
    val ChevronUp: ImageVector by lazy { icon("ChevronUp") { stroke("M4.5,15 L12,7.5 L19.5,15", 2f) } }

    /** chevron.up.chevron.down: the menu picker hint. */
    val ChevronUpDown: ImageVector by lazy { icon("ChevronUpDown") { stroke("M7.5,9 L12,4.5 L16.5,9 M7.5,15 L12,19.5 L16.5,15", 2f) } }

    /** Back buttons use chevron.left, as on iOS. */
    val Back: ImageVector get() = ChevronLeft

    val ArrowRight: ImageVector by lazy { icon("ArrowRight") { stroke("M4.5,12 H19 M13,6 L19,12 L13,18", 2f) } }

    /** arrow.uturn.backward: Undo. */
    val Undo: ImageVector get() = GeneratedAppIcons.Undo

    /** arrow.clockwise. */
    val ArrowClockwise: ImageVector by lazy {
        icon("ArrowClockwise") { stroke("M19.2,13.4 A7.5,7.5 0 1 1 17.2,6.6 M18,2.8 V7.4 H13.4") }
    }

    /** clock.arrow.circlepath: history. */
    val History: ImageVector by lazy {
        icon("History") {
            stroke("M4.6,13.2 A7.6,7.6 0 1 0 6.4,6.6 M2.8,4.6 L6.3,7 L8.4,3.4")
            stroke("M12,8 V12.5 L15,14.5")
        }
    }

    /** trash: a lid with a handle over a tapered bin. */
    val Trash: ImageVector get() = GeneratedAppIcons.Trash

    val Ellipsis: ImageVector get() = GeneratedAppIcons.More

    /** magnifyingglass. */
    val Search: ImageVector get() = GeneratedAppIcons.Search

    /** play.fill with softened corners. */
    val PlayFill: ImageVector by lazy {
        icon("PlayFill") { fill("M7,5.2 V18.8 A1.2,1.2 0 0 0 8.8,19.8 L19.6,13 A1.2,1.2 0 0 0 19.6,11 L8.8,4.2 A1.2,1.2 0 0 0 7,5.2 Z") }
    }

    val Pencil: ImageVector get() = GeneratedAppIcons.Edit

    /** square.and.arrow.up. */
    val Share: ImageVector get() = GeneratedAppIcons.Export

    val Person: ImageVector by lazy {
        icon("Person") { stroke(circle(12f, 7.8f, 4f) + " M4.5,20.8 C4.5,16.9 7.9,14.6 12,14.6 C16.1,14.6 19.5,16.9 19.5,20.8") }
    }

    val Calendar: ImageVector get() = GeneratedAppIcons.Calendar

    val StarFill: ImageVector by lazy { icon("StarFill") { fill(star5(12f, 12.6f, 10f, 4.3f)) } }

    /** checkmark.circle.fill: the check is cut out of the disc. */
    val CheckmarkCircleFill: ImageVector by lazy {
        icon("CheckmarkCircleFill") { fill(circle(12f, 12f, 10f) + " M6.9,12.9 L10.6,16.6 L17.3,9.6 L15.8,8.2 L10.6,13.7 L8.3,11.4 Z", evenOdd = true) }
    }

    /** xmark.circle.fill: a search field's clear button. */
    val XmarkCircleFill: ImageVector by lazy {
        icon("XmarkCircleFill") {
            fill(
                circle(12f, 12f, 10f) + " M8.8,7.4 L12,10.6 L15.2,7.4 L16.6,8.8 L13.4,12 L16.6,15.2 L15.2,16.6 L12,13.4 L8.8,16.6 L7.4,15.2 L10.6,12 L7.4,8.8 Z",
                evenOdd = true,
            )
        }
    }

    /** arrow.up.circle.fill: send. */
    val ArrowUpCircleFill: ImageVector by lazy {
        icon("ArrowUpCircleFill") {
            fill(circle(12f, 12f, 10f) + " M11,17.5 V10.4 L8.3,13.1 L6.9,11.7 L12,6.6 L17.1,11.7 L15.7,13.1 L13,10.4 V17.5 Z", evenOdd = true)
        }
    }

    /** exclamationmark.triangle. */
    val Warning: ImageVector by lazy {
        icon("Warning") {
            stroke("M10.3,4.2 A2,2 0 0 1 13.7,4.2 L21,17.3 A2,2 0 0 1 19.3,20.3 H4.7 A2,2 0 0 1 3,17.3 Z M12,9.3 V13.6")
            fill(circle(12f, 16.8f, 1.2f))
        }
    }

    val Lock: ImageVector by lazy {
        icon("Lock") {
            stroke("M7,10.5 H17 A2,2 0 0 1 19,12.5 V19 A2,2 0 0 1 17,21 H7 A2,2 0 0 1 5,19 V12.5 A2,2 0 0 1 7,10.5 Z M8,10.5 V7.5 A4,4 0 0 1 16,7.5 V10.5")
        }
    }

    val House: ImageVector get() = GeneratedAppIcons.Home

    /** line.3.horizontal. */
    val Menu: ImageVector get() = GeneratedAppIcons.Grip

    /** line.3.horizontal.decrease: filters. */
    val Filter: ImageVector get() = GeneratedAppIcons.Filter

    /** list.bullet. */
    val ListBullet: ImageVector by lazy {
        icon("ListBullet") {
            fill(circle(4.8f, 6.5f, 1.4f) + circle(4.8f, 12f, 1.4f) + circle(4.8f, 17.5f, 1.4f))
            stroke("M9,6.5 H20 M9,12 H20 M9,17.5 H20")
        }
    }
    /** camera. */
    val Camera: ImageVector get() = GeneratedAppIcons.Camera

    /** list.bullet.clipboard. */
    val Clipboard: ImageVector get() = GeneratedAppIcons.Clipboard
    /** chart.bar.xaxis. */
    val ChartBar: ImageVector get() = GeneratedAppIcons.ChartBar

    /** medal: a ribbon over a disc with a star. */
    val Medal: ImageVector by lazy {
        icon("Medal") {
            stroke("M7.5,3 H16.5 M7.5,3 L10.3,9.4 M16.5,3 L13.7,9.4" + circle(12f, 14.8f, 5.6f))
            fill(star5(12f, 15f, 2.8f, 1.2f))
        }
    }

    /** chart.line.uptrend.xyaxis. */
    val ChartLine: ImageVector get() = GeneratedAppIcons.Trend

    /** scalemass.fill: a weight with a ring on top. */
    val Scalemass: ImageVector get() = GeneratedAppIcons.Weight

    /** function: f(x). */
    val Function: ImageVector by lazy {
        icon("Function") {
            stroke("M10,4.6 C8.2,4.2 7.4,5.4 7.1,7.2 L5.4,17.6 C5.1,19.4 4.3,20.1 2.8,19.8 M4.4,10.3 H9.4", 1.7f)
            stroke("M13.2,7.6 C11.7,9.6 11.7,14.4 13.2,16.4 M20.6,7.6 C22.1,9.6 22.1,14.4 20.6,16.4 M15,9.9 L18.8,14.1 M18.8,9.9 L15,14.1", 1.7f)
        }
    }

    /** dumbbell.fill. */
    val Dumbbell: ImageVector get() = GeneratedAppIcons.Dumbbell

    /** person.2. */
    val Person2: ImageVector get() = GeneratedAppIcons.People

    /** globe. */
    val Globe: ImageVector by lazy {
        icon("Globe") {
            stroke(circle(12f, 12f, 9f) + " M3,12 H21 M12,3 C8.8,6.2 8.8,17.8 12,21 M12,3 C15.2,6.2 15.2,17.8 12,21 M4.6,7.5 H19.4 M4.6,16.5 H19.4", 1.6f)
        }
    }

    /** target. */
    val Target: ImageVector get() = GeneratedAppIcons.Target

    /** brain.head.profile, simplified to the head's outline. */
    val HeadProfile: ImageVector by lazy {
        icon("HeadProfile") {
            stroke("M15,21 V17.6 H17.4 A1.6,1.6 0 0 0 19,16 V13.6 L20.7,12.9 L19,9.6 C19,5.6 15.9,3 12,3 C8,3 5,6 5,10 C5,12.6 6.2,14.4 7.6,15.5 V21")
            stroke("M10,8.2 C10.4,6.9 12.6,6.6 13.4,7.9 C14.9,7.7 15.6,9.6 14.6,10.5 C15.1,11.9 13.7,12.9 12.6,12.2 C11.7,13.1 10,12.6 10.1,11.2 C8.9,10.9 8.9,8.6 10,8.2 Z", 1.5f)
        }
    }

    /** paintpalette. */
    val Palette: ImageVector by lazy {
        icon("Palette") {
            stroke("M12,3 C7,3 3,6.8 3,11.6 C3,16.4 7,20.5 11.6,20.5 C13,20.5 13.6,19.6 13.2,18.4 C12.7,17 13.6,15.8 15.1,15.8 H17 C19.3,15.8 21,14 21,11.4 C21,6.7 17,3 12,3 Z")
            fill(circle(7.4f, 11.6f, 1.35f) + circle(9.6f, 7.6f, 1.35f) + circle(14.3f, 7.3f, 1.35f) + circle(17.4f, 10.4f, 1.35f))
        }
    }

    /** figure.stand. */
    val FigureStand: ImageVector by lazy {
        icon("FigureStand") {
            fill(circle(12f, 4.3f, 2.1f))
            stroke("M12,8.4 V14.2 L9.7,21 M12,14.2 L14.3,21 M7,10.6 L12,8.4 L17,10.6", 2.1f)
        }
    }

    /** timer. */
    val Timer: ImageVector get() = GeneratedAppIcons.Timer

    /** flame. */
    val Flame: ImageVector get() = GeneratedAppIcons.Flame

    /** flag. */
    val Flag: ImageVector by lazy {
        icon("Flag") { stroke("M5,21 V3.8 M5,4.6 C8,2.8 10.5,6.2 13.5,4.6 C15.5,3.6 17.5,3.8 19,4.5 V13.5 C17.5,12.8 15.5,12.6 13.5,13.6 C10.5,15.2 8,11.8 5,13.5") }
    }

    /** square.and.arrow.down. */
    val Download: ImageVector by lazy {
        icon("Download") {
            stroke("M12,3 V14.2 M8,10.4 L12,14.2 L16,10.4")
            stroke("M8.8,9 H7.5 A2.5,2.5 0 0 0 5,11.5 V19 A2.5,2.5 0 0 0 7.5,21.5 H16.5 A2.5,2.5 0 0 0 19,19 V11.5 A2.5,2.5 0 0 0 16.5,9 H15.2")
        }
    }

    /** gearshape. */
    val Gear: ImageVector get() = GeneratedAppIcons.Settings

    /** hand.raised. */
    val HandRaised: ImageVector get() = GeneratedAppIcons.HandRaised

    /** rectangle.portrait.and.arrow.right: sign out. */
    val SignOut: ImageVector by lazy {
        icon("SignOut") {
            stroke("M13.5,7.5 V5.5 A2,2 0 0 0 11.5,3.5 H6 A2,2 0 0 0 4,5.5 V18.5 A2,2 0 0 0 6,20.5 H11.5 A2,2 0 0 0 13.5,18.5 V16.5")
            stroke("M9,12 H20.5 M17,8.5 L20.5,12 L17,15.5")
        }
    }
}

internal fun tracedAppIcon(name: String, path: String): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 192f, viewportHeight = 192f)
        .apply { fill(path, evenOdd = true) }
        .build()

private fun icon(name: String, block: ImageVector.Builder.() -> Unit): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .apply(block)
        .build()

private fun ImageVector.Builder.stroke(path: String, width: Float = 1.8f) {
    addPath(
        pathData = addPathNodes(path),
        stroke = SolidColor(Color.Black),
        strokeLineWidth = width,
        strokeLineCap = StrokeCap.Round,
        strokeLineJoin = StrokeJoin.Round,
    )
}

private fun ImageVector.Builder.fill(path: String, evenOdd: Boolean = false) {
    addPath(
        pathData = addPathNodes(path),
        fill = SolidColor(Color.Black),
        pathFillType = if (evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
    )
}

private fun f(v: Float) = "%.2f".format(java.util.Locale.US, v)

/** A full circle as two arcs. */
private fun circle(cx: Float, cy: Float, r: Float) =
    " M${f(cx - r)},${f(cy)} A${f(r)},${f(r)} 0 1 0 ${f(cx + r)},${f(cy)} A${f(r)},${f(r)} 0 1 0 ${f(cx - r)},${f(cy)} Z"

/** A four-point sparkle: points on the axes, sides curving in toward the centre. */
private fun star4(cx: Float, cy: Float, r: Float): String {
    val k = r * 0.16f
    return " M${f(cx)},${f(cy - r)}" +
        " Q${f(cx + k)},${f(cy - k)} ${f(cx + r)},${f(cy)}" +
        " Q${f(cx + k)},${f(cy + k)} ${f(cx)},${f(cy + r)}" +
        " Q${f(cx - k)},${f(cy + k)} ${f(cx - r)},${f(cy)}" +
        " Q${f(cx - k)},${f(cy - k)} ${f(cx)},${f(cy - r)} Z"
}

/** A five-point star. */
private fun star5(cx: Float, cy: Float, outer: Float, inner: Float): String = buildString {
    for (i in 0 until 10) {
        val r = if (i % 2 == 0) outer else inner
        val a = Math.toRadians(-90.0 + i * 36.0)
        val x = cx + (r * cos(a)).toFloat()
        val y = cy + (r * sin(a)).toFloat()
        append(if (i == 0) " M" else " L").append(f(x)).append(',').append(f(y))
    }
    append(" Z")
}

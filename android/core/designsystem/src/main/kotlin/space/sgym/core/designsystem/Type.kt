package space.sgym.core.designsystem

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em

/**
 * Intern (bvvst/intern, a fully rounded Inter variant, SIL OFL, see `INTERN_OFL.txt`), the app-wide typeface.
 * One variable font file serves every weight.
 */
@OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)
val InternFontFamily: FontFamily = FontFamily(
    listOf(100, 200, 300, 400, 500, 600, 700, 800, 900).map { weight ->
        Font(
            R.font.intern_variable,
            weight = FontWeight(weight),
            variationSettings = FontVariation.Settings(FontVariation.weight(weight)),
        )
    },
)

/** Same digit width for counters (timers, rulers), in place of a monospace font. */
const val TabularNumbers = "tnum"

private val Default = Typography()

/**
 * Inter's "dynamic metrics" tracking (rsms.me/inter/dynmetrics): slightly negative,
 * tighter as text gets bigger. Replaces Material's positive tracking, which reads loose in Inter.
 */
internal fun interTracking(fontSizeSp: Float): Float =
    (-0.0223 + 0.185 * kotlin.math.exp(-0.1745 * fontSizeSp)).toFloat()

private fun TextStyle.inter(): TextStyle =
    copy(fontFamily = InternFontFamily, letterSpacing = interTracking(fontSize.value).em)

/** Material 3 type scale set in Inter. */
val SGymTypography = Typography(
    displayLarge = Default.displayLarge.inter(),
    displayMedium = Default.displayMedium.inter(),
    displaySmall = Default.displaySmall.inter(),
    headlineLarge = Default.headlineLarge.inter(),
    headlineMedium = Default.headlineMedium.inter(),
    headlineSmall = Default.headlineSmall.inter(),
    titleLarge = Default.titleLarge.inter(),
    titleMedium = Default.titleMedium.inter(),
    titleSmall = Default.titleSmall.inter(),
    bodyLarge = Default.bodyLarge.inter(),
    bodyMedium = Default.bodyMedium.inter(),
    bodySmall = Default.bodySmall.inter(),
    labelLarge = Default.labelLarge.inter(),
    labelMedium = Default.labelMedium.inter(),
    labelSmall = Default.labelSmall.inter(),
)

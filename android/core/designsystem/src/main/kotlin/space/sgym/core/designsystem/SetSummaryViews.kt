package space.sgym.core.designsystem

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit
import java.util.Locale

private fun summaryNumber(value: Double): String =
    if (value % 1.0 == 0.0) value.toLong().toString() else String.format(Locale.getDefault(), "%.1f", value)

/** Compact set values with muted separators and units, matching the iOS SetSummary. */
@Composable
fun SetSummaryText(
    sets: List<SetMetrics>,
    unit: WeightUnit,
    modifier: Modifier = Modifier,
    color: Color = MaterialTheme.colorScheme.onSurface,
    separator: String = ", ",
    maxLines: Int = 2,
    fontSize: TextUnit = TextUnit.Unspecified,
    /** How strongly "@", units and separators show next to the values. */
    mutedAlpha: Float = 0.5f,
    textAlign: androidx.compose.ui.text.style.TextAlign? = null,
    /** Shrink (down to 62 %) instead of wrapping, like iOS `adjustsFontSizeToFitWidth`. */
    shrinkToFit: Boolean = false,
) {
    val muted = color.copy(alpha = color.alpha * mutedAlpha)
    val text = buildAnnotatedString {
        sets.forEachIndexed { index, set ->
            if (index > 0) withStyle(SpanStyle(color = muted)) { append(separator) }
            if (set.kind == MetricsKind.STRENGTH) {
                val reps = set.reps
                val weight = set.weightLb ?: 0.0
                if (reps != null) {
                    withStyle(SpanStyle(color = color, fontWeight = FontWeight.SemiBold)) { append(reps.toString()) }
                    withStyle(SpanStyle(color = muted)) { append(if (weight > 0) "\u00a0@\u00a0" else if (reps == 1) " rep" else " reps") }
                }
                if (weight > 0) {
                    withStyle(SpanStyle(color = color, fontWeight = FontWeight.SemiBold)) { append(summaryNumber(unit.fromLb(weight))) }
                    withStyle(SpanStyle(color = muted)) { append("\u200a${unit.symbol}") }
                }
            } else {
                withStyle(SpanStyle(color = color, fontWeight = FontWeight.SemiBold)) { append(set.format(unit)) }
            }
        }
    }
    Text(
        text = text,
        modifier = modifier,
        style = MaterialTheme.typography.bodyMedium,
        fontSize = fontSize,
        // Size the line box to the chart label so it can fit in short steps.
        lineHeight = if (shrinkToFit) 1.2.em else TextUnit.Unspecified,
        maxLines = maxLines,
        overflow = if (shrinkToFit) TextOverflow.Clip else TextOverflow.Ellipsis,
        textAlign = textAlign,
        softWrap = !shrinkToFit,
        autoSize = if (shrinkToFit && fontSize.isSp) androidx.compose.foundation.text.TextAutoSize.StepBased(minFontSize = fontSize * 0.62f, maxFontSize = fontSize, stepSize = 0.5.sp) else null,
    )
}

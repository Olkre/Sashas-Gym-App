package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToLong
import space.sgym.core.designsystem.TabularNumbers
import space.sgym.core.model.OneRepMax
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.trimmed

/**
 * 1RM calculator from Settings and Coach (iOS `OneRepMaxViewController`). Enter a set you've done to
 * see your estimated max and what you could lift for 1–12 reps; with 1 rep the weight is your max.
 * Values stay in the chosen weight unit; nothing is saved.
 */
@Composable
fun OneRepMaxScreen(
    onBack: () -> Unit,
    viewModel: OneRepMaxViewModel = hiltViewModel(),
) {
    val unit by viewModel.weightUnit.collectAsStateWithLifecycle()
    OneRepMaxContent(unit = unit, onBack = onBack)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun OneRepMaxContent(unit: WeightUnit, onBack: () -> Unit) {
    var weightText by rememberSaveable { mutableStateOf("") }
    var repsText by rememberSaveable { mutableStateOf("") }
    val weight = parseWeight(weightText)
    val reps = repsText.toIntOrNull() ?: 0
    val max = OneRepMax.estimate(weight, reps.toDouble())
    val weightFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) { if (weightText.isEmpty()) weightFocus.requestFocus() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("1RM calculator") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().imePadding().testTag("one_rep_max"),
            contentPadding = PaddingValues(
                start = 16.dp,
                end = 16.dp,
                top = padding.calculateTopPadding() + 4.dp,
                bottom = padding.calculateBottomPadding() + 28.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            item {
                Text(
                    "Enter a set you've done. Use 1 rep to start from your max.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            item {
                CalculatorCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        NumberField(
                            title = "Weight",
                            value = weightText,
                            onValueChange = { if (isWeightInput(it)) weightText = it },
                            suffix = unit.symbol,
                            placeholder = if (unit == WeightUnit.LB) "225" else "100",
                            keyboardType = KeyboardType.Decimal,
                            imeAction = ImeAction.Next,
                            modifier = Modifier.weight(1f).focusRequester(weightFocus).testTag("one_rep_max_weight"),
                        )
                        NumberField(
                            title = "Reps",
                            value = repsText,
                            onValueChange = { if (isRepsInput(it)) repsText = it },
                            suffix = null,
                            placeholder = "5",
                            keyboardType = KeyboardType.Number,
                            imeAction = ImeAction.Done,
                            modifier = Modifier.weight(1f).testTag("one_rep_max_reps"),
                        )
                    }
                }
            }
            item {
                CalculatorCard {
                    Text(
                        "Estimated 1RM",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(verticalAlignment = Alignment.Bottom) {
                        Text(
                            if (max > 0) formatLoad(max.roundToLong().toDouble()) else "–",
                            fontSize = 48.sp,
                            fontWeight = FontWeight.Bold,
                            color = if (max > 0) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.outline,
                            modifier = Modifier.testTag("one_rep_max_result"),
                        )
                        if (max > 0) {
                            Text(
                                " ${unit.symbol}",
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(bottom = 10.dp),
                            )
                        }
                    }
                    Text(
                        resultDetail(weight, reps, unit),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            item {
                CalculatorCard(spacing = 10.dp) {
                    Text(
                        "Rep maxes",
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.semantics { heading() },
                    )
                    Column {
                        val rows = OneRepMax.table(max, unit)
                        if (rows.isEmpty()) {
                            (1..12).forEach { count -> RepRow(count, null, null, highlighted = false, unit = unit) }
                        } else {
                            rows.forEach { row -> RepRow(row.reps, row.weight, row.percent, highlighted = row.reps == reps, unit = unit) }
                        }
                    }
                }
            }
            item {
                Text(
                    "Uses the Epley formula, the same estimate as your exercise charts and the 1000 club. " +
                        "Rep weights are rounded to the nearest ${if (unit == WeightUnit.LB) "5 lb" else "2.5 kg"}. " +
                        "Estimates are less reliable above 10 reps.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.outline,
                )
            }
        }
    }
}

@Composable
private fun CalculatorCard(spacing: androidx.compose.ui.unit.Dp = 2.dp, content: @Composable () -> Unit) {
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(spacing)) { content() }
    }
}

@Composable
private fun NumberField(
    title: String,
    value: String,
    onValueChange: (String) -> Unit,
    suffix: String?,
    placeholder: String,
    keyboardType: KeyboardType,
    imeAction: ImeAction,
    modifier: Modifier,
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(title) },
        placeholder = { Text(placeholder, fontSize = 28.sp, fontWeight = FontWeight.Bold) },
        suffix = suffix?.let { { Text(it) } },
        textStyle = TextStyle(fontSize = 28.sp, fontWeight = FontWeight.Bold),
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = keyboardType, imeAction = imeAction),
        shape = RoundedCornerShape(12.dp),
        modifier = modifier.semantics { contentDescription = suffix?.let { "$title in $it" } ?: title },
    )
}

@Composable
private fun RepRow(reps: Int, weight: Double?, percent: Int?, highlighted: Boolean, unit: WeightUnit) {
    val accent = MaterialTheme.colorScheme.primary
    val repsLabel = if (reps == 1) "1 rep" else "$reps reps"
    val weightLabel = weight?.let { "${formatLoad(it)} ${unit.symbol}" } ?: "–"
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (highlighted) Modifier.background(accent.copy(alpha = 0.1f), RoundedCornerShape(10.dp)) else Modifier)
            .padding(horizontal = 10.dp, vertical = 9.dp)
            .clearAndSetSemantics {
                contentDescription = if (weight != null) "$repsLabel: $weightLabel, ${percent ?: 0} percent" else repsLabel
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            repsLabel,
            style = MaterialTheme.typography.bodyLarge,
            fontWeight = if (highlighted) FontWeight.SemiBold else FontWeight.Normal,
            color = if (highlighted) accent else MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.weight(1f),
        )
        Text(
            weightLabel,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            style = MaterialTheme.typography.bodyLarge.copy(fontFeatureSettings = TabularNumbers),
            color = when {
                weight == null -> MaterialTheme.colorScheme.outline
                highlighted -> accent
                else -> MaterialTheme.colorScheme.onSurface
            },
            textAlign = TextAlign.End,
        )
        Text(
            percent?.let { "$it%" } ?: "",
            fontSize = 13.sp,
            style = MaterialTheme.typography.bodyLarge.copy(fontFeatureSettings = TabularNumbers),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.End,
            modifier = Modifier.width(52.dp),
        )
    }
}

private fun resultDetail(weight: Double, reps: Int, unit: WeightUnit): String = when {
    weight <= 0 || reps <= 0 -> "Add a weight and reps."
    reps == 1 -> "That's your max."
    else -> "From ${formatLoad(weight)} ${unit.symbol} × $reps" + if (reps > 12) ". Above 12 reps this is a rough guess." else ""
}

/** Up to one decimal place, without a trailing ".0" (iOS `Format.load`). */
private fun formatLoad(value: Double): String = (Math.round(value * 10) / 10.0).trimmed()

/** Digits with at most one decimal separator (either '.' or ','), up to seven characters. */
internal fun isWeightInput(text: String): Boolean =
    text.length <= 7 && text.all { it.isDigit() || it == '.' || it == ',' } && text.count { it == '.' || it == ',' } <= 1

/** Whole reps, up to three digits. */
internal fun isRepsInput(text: String): Boolean = text.length <= 3 && text.all { it.isDigit() }

internal fun parseWeight(text: String): Double = text.replace(',', '.').toDoubleOrNull() ?: 0.0

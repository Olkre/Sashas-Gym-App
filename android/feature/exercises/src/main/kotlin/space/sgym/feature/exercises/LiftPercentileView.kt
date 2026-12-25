package space.sgym.feature.exercises

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.text.NumberFormat
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.roundToInt
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.OneRepMax
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit

@Composable
internal fun LiftPercentileDialog(
    lift: LiftPercentile,
    exerciseName: String,
    unit: WeightUnit,
    recentSets: List<SetMetrics>,
    profile: PercentileProfile,
    onDismiss: () -> Unit,
) {
    var population by remember { mutableStateOf(PercentilePopulation.GYM) }
    // Fields start from the account's profile and latest weigh-in until edited here; nothing is written back.
    var sexChoice by remember { mutableStateOf<String?>(null) }
    var bodyWeightEdit by remember { mutableStateOf<String?>(null) }
    val sex = sexChoice ?: profile.sex
    val bodyWeight = bodyWeightEdit ?: profile.bodyWeightText(unit)
    var maxWeight by remember { mutableStateOf("") }
    var age by remember { mutableStateOf("") }
    var result by remember { mutableStateOf<LiftPercentile.Result?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var request by remember { mutableStateOf<Job?>(null) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val uri = LocalUriHandler.current
    val body = bodyWeight.weightValue()
    val max = maxWeight.weightValue()
    val ageValue = age.trim().toIntOrNull()
    val validAge = population != PercentilePopulation.GYM || age.isBlank() || (ageValue ?: 0) in 18..80
    val recentEstimateLb = remember(lift, recentSets, body, unit) {
        val base = if (lift.includesBodyWeight) body?.let(unit::toLb) else 0.0
        base?.let { bodyWeightLb ->
            recentSets.asSequence().mapNotNull { set ->
                val reps = set.reps ?: 0
                val weight = set.weightLb ?: 0.0
                if (set.kind == MetricsKind.STRENGTH && reps in 1..10 && weight >= 0) {
                    OneRepMax.estimate(bodyWeightLb + weight, reps.toDouble()).takeIf { it.isFinite() && it > 0 }
                } else null
            }.maxOrNull()
        }
    }

    fun clearResult() {
        request?.cancel()
        request = null
        result = null
        message = null
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Strength percentile") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(exerciseName)
                Text("Population", style = MaterialTheme.typography.labelLarge)
                val populations = if (lift.hasCompetition) PercentilePopulation.entries else listOf(PercentilePopulation.GYM)
                for (option in populations) {
                    FilterChip(
                        selected = population == option,
                        onClick = { clearResult(); population = option },
                        label = { Text(option.label) },
                    )
                }
                Text("Sex category", style = MaterialTheme.typography.labelLarge)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = sex == "female", onClick = { clearResult(); sexChoice = "female" }, label = { Text("Female") })
                    FilterChip(selected = sex == "male", onClick = { clearResult(); sexChoice = "male" }, label = { Text("Male") })
                }
                OutlinedTextField(
                    value = bodyWeight,
                    onValueChange = { clearResult(); bodyWeightEdit = it },
                    label = { Text("Body weight (${unit.symbol})") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                )
                if (population == PercentilePopulation.GYM) {
                    OutlinedTextField(
                        value = age,
                        onValueChange = { clearResult(); age = it },
                        label = { Text("Age (optional, 18–80)") },
                        isError = !validAge,
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    )
                }
                OutlinedTextField(
                    value = maxWeight,
                    onValueChange = { clearResult(); maxWeight = it },
                    label = {
                        val label = if (lift.includesBodyWeight) "Total one-rep max" else "One-rep max"
                        Text("$label (${unit.symbol})")
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                )
                if (lift.includesBodyWeight) {
                    Text("Include your body weight plus any added weight.", style = MaterialTheme.typography.bodySmall)
                }
                if (recentEstimateLb != null) {
                    TextButton(onClick = {
                        clearResult()
                        maxWeight = NumberFormat.getNumberInstance().apply {
                            maximumFractionDigits = 1
                            isGroupingUsed = false
                        }.format(unit.fromLb(recentEstimateLb))
                    }) { Text("Use best recent estimate") }
                }
                Text("Compare sends the lift, one-rep max, body weight, sex category, and optional age to FitnessVolt.")
                if (request != null) LinearProgressIndicator(Modifier.fillMaxWidth())
                result?.let {
                    Text("Percentile ${it.percentile.roundToInt()}", style = MaterialTheme.typography.titleLarge)
                    LinearProgressIndicator(progress = { (it.percentile / 100).toFloat() }, Modifier.fillMaxWidth())
                    Text("${NumberFormat.getIntegerInstance().format(it.sampleSize)} comparison results · ${population.source}")
                }
                message?.let { Text(it) }
                TextButton(onClick = { uri.openUri(LiftPercentile.ATTRIBUTION) }) { Text("Powered by FitnessVolt") }
            }
        },
        confirmButton = {
            val selectedSex = sex
            Button(
                enabled = selectedSex != null && body != null && max != null && validAge && request == null,
                onClick = {
                    if (selectedSex != null && body != null && max != null) {
                        clearResult()
                        focus.clearFocus()
                        request = scope.launch {
                            try {
                                result = lift.compare(population, selectedSex, body, max, unit, ageValue)
                                if (result == null) message = "No percentile is available for this group."
                            } catch (error: CancellationException) {
                                throw error
                            } catch (_: Exception) {
                                message = "Couldn’t load the percentile. Try again."
                            }
                            request = null
                        }
                    }
                },
            ) { Text("Compare") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Done") } },
    )
}

private fun String.weightValue() = trim().replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it > 0 }

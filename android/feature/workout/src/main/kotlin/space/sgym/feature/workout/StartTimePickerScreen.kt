package space.sgym.feature.workout

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StartTimePickerDialog(
    currentStartedAtMillis: Long,
    onDismiss: () -> Unit,
    onSave: (Long) -> Unit,
) {
    var selectedMillis by remember(currentStartedAtMillis) { mutableLongStateOf(currentStartedAtMillis) }
    val timeFormatter = remember {
        DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault())
    }

    val now = System.currentTimeMillis()
    val elapsedMinutes = ((now - selectedMillis) / 60_000).coerceAtLeast(0)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Workout Start Time") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = timeFormatter.format(Instant.ofEpochMilli(selectedMillis)),
                        style = MaterialTheme.typography.headlineMedium,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    Text(
                        text = if (elapsedMinutes == 0L) "Started just now" else "Started $elapsedMinutes min ago",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                Text("Quick presets:", style = MaterialTheme.typography.labelMedium)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    AssistChip(
                        onClick = { selectedMillis = now },
                        label = { Text("Just now") },
                    )
                    listOf(5, 10, 15, 30, 45, 60).forEach { mins ->
                        AssistChip(
                            onClick = { selectedMillis = now - mins * 60_000L },
                            label = { Text("${mins}m ago") },
                        )
                    }
                }

                Text("Adjust:", style = MaterialTheme.typography.labelMedium)
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                ) {
                    OutlinedButton(onClick = { selectedMillis -= 5 * 60_000L }) { Text("-5m") }
                    OutlinedButton(onClick = { selectedMillis -= 15 * 60_000L }) { Text("-15m") }
                    OutlinedButton(
                        onClick = { selectedMillis = (selectedMillis + 5 * 60_000L).coerceAtMost(now) },
                        enabled = selectedMillis + 5 * 60_000L <= now,
                    ) { Text("+5m") }
                    OutlinedButton(
                        onClick = { selectedMillis = (selectedMillis + 15 * 60_000L).coerceAtMost(now) },
                        enabled = selectedMillis + 15 * 60_000L <= now,
                    ) { Text("+15m") }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(selectedMillis) }) {
                Text("Save")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("Cancel")
            }
        },
    )
}

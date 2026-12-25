package space.sgym.feature.settings

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import space.sgym.core.data.WorkoutImportPreview

@Composable
internal fun WorkoutImportDialog(
    onClose: () -> Unit,
    onCoach: (() -> Unit)?,
    previewExport: suspend (String, String) -> WorkoutImportPreview,
    saveWorkout: suspend (String) -> Boolean,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var file by remember { mutableStateOf<Uri?>(null) }
    var localTime by remember { mutableStateOf(true) }
    var preview by remember { mutableStateOf<WorkoutImportPreview?>(null) }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            file = uri
            preview = null
            status = "Export selected."
        }
    }
    val ready = preview?.workouts.orEmpty().mapNotNull { it.payload }
    val formatter = remember {
        DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault())
    }
    AlertDialog(
        onDismissRequest = { if (!busy) onClose() },
        title = { Text("Import workouts") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Choose an SGym CSV or JSON export, then review it before saving.")
                TextButton(
                    enabled = !busy,
                    onClick = { picker.launch(arrayOf("text/csv", "text/comma-separated-values", "application/json", "text/plain", "application/octet-stream", "application/vnd.ms-excel")) },
                ) { Text(if (file == null) "Choose export" else "Choose another export") }
                if (file != null) {
                    TextButton(enabled = !busy, onClick = {
                        localTime = !localTime
                        preview = null
                    }) { Text(if (localTime) "CSV dates: device time zone" else "CSV dates: UTC") }
                }
                if (onCoach != null) {
                    TextButton(enabled = !busy, onClick = onCoach) { Text("Use Coach for screenshots or notes") }
                }
                if (status.isNotEmpty()) Text(status)
                preview?.let { result ->
                    Text("Weight units: ${result.unit}. Duplicates and workouts with unmatched exercises are skipped.")
                    LazyColumn(Modifier.heightIn(max = 240.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(result.workouts) { workout ->
                            Column {
                                val date = formatter.format(Instant.ofEpochMilli(workout.startedAt.toLong()))
                                val state = when {
                                    workout.duplicate -> "Possible duplicate"
                                    workout.payload == null -> "Unmatched exercises"
                                    else -> "Ready"
                                }
                                Text(workout.title, style = MaterialTheme.typography.titleSmall)
                                Text("$date · ${workout.setCount} sets · $state")
                                workout.exercises.forEach { exercise ->
                                    Text(exercise.match ?: "${exercise.name} · No unique match")
                                }
                            }
                        }
                    }
                }
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = onClose) { Text("Close") } },
        confirmButton = {
            Button(
                enabled = !busy && (if (preview == null) file != null else ready.isNotEmpty()),
                onClick = {
                    busy = true
                    scope.launch {
                        var imported = 0
                        try {
                            if (preview == null) {
                                status = "Reviewing export…"
                                val uri = requireNotNull(file)
                                val text = withContext(Dispatchers.IO) {
                                    context.contentResolver.openInputStream(uri)?.use { input ->
                                        val bytes = ByteArray(2_000_001)
                                        var size = 0
                                        while (size < bytes.size) {
                                            val count = input.read(bytes, size, bytes.size - size)
                                            if (count < 0) break
                                            size += count
                                        }
                                        require(size < bytes.size) { "Choose an export under 2 MB." }
                                        String(bytes, 0, size, Charsets.UTF_8)
                                    } ?: error("Couldn't open that export.")
                                }
                                preview = previewExport(text, if (localTime) ZoneId.systemDefault().id else "UTC")
                                status = ""
                            } else {
                                var skipped = 0
                                for (payload in ready) {
                                    status = "Saving workouts… ${imported + skipped} of ${ready.size}"
                                    if (saveWorkout(payload)) imported++ else skipped++
                                }
                                preview = null
                                status = "Imported $imported workouts. Skipped $skipped already saved."
                            }
                        } catch (error: CancellationException) {
                            throw error
                        } catch (error: Exception) {
                            preview = null
                            status = if (imported > 0) "Imported $imported before stopping. ${error.message}" else error.message ?: "Couldn't read the export."
                        } finally {
                            busy = false
                        }
                    }
                },
            ) { Text(if (preview == null) "Review export" else "Import ${ready.size} workouts") }
        },
    )
}

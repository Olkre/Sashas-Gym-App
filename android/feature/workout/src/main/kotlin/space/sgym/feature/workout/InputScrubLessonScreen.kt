package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import space.sgym.core.model.SetValueScrub
import space.sgym.core.model.WeightUnit

/**
 * Interactive two-step practice sheet matching iOS `InputScrubLessonViewController`.
 * Shown automatically once on the user's first workout session and accessible anytime from
 * Training features -> Input scrubbing.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InputScrubLessonSheet(
    unit: WeightUnit,
    onDismiss: () -> Unit,
    onMarkFamiliar: () -> Unit = {},
) {
    val kind = weightScrubKind(unit)
    var stepIndex by remember { mutableIntStateOf(0) }
    var weight by remember(unit) { mutableDoubleStateOf(if (unit == WeightUnit.KG) 60.0 else 135.0) }
    var practiced by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { onMarkFamiliar() }

    val title = if (stepIndex == 0) "Make a small adjustment" else "Switch to larger steps"
    val instruction = if (stepIndex == 0) {
        "Drag the weight a short distance sideways. Right adds weight and left subtracts. The same gesture works on reps."
    } else {
        "Hold the weight until the ruler appears. Slide down for bigger steps or up for smaller ones, then move sideways to change the weight."
    }
    val accent = MaterialTheme.colorScheme.primary

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "Input scrubbing",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                )
                IconButton(onClick = onDismiss) {
                    Icon(FastIcons.Xmark, contentDescription = "Close")
                }
            }

            Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            Text(instruction, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

            Surface(
                shape = RoundedCornerShape(24.dp),
                color = MaterialTheme.colorScheme.surfaceContainerHigh,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 22.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        "Practice weight",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            FastIcons.ChevronLeft,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
                        )
                        Icon(
                            FastIcons.ChevronRight,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
                        )
                    }
                    ScrubbableValue(
                        kind = kind,
                        value = weight,
                        accent = accent,
                        pillCorner = 14.dp,
                        onChange = { next ->
                            weight = next
                            practiced = true
                        },
                        onEnd = {},
                    ) {
                        val (valueText, unitLabel) = SetValueScrub.display(weight, kind)
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(14.dp))
                                .background(accent.copy(alpha = 0.12f))
                                .padding(horizontal = 22.dp, vertical = 12.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                "$valueText $unitLabel",
                                style = MaterialTheme.typography.headlineSmall,
                                fontWeight = FontWeight.Bold,
                                color = accent,
                            )
                        }
                    }
                    if (stepIndex > 0) {
                        Icon(
                            FastIcons.ChevronDown,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
                        )
                    } else {
                        Spacer(Modifier.height(24.dp))
                    }
                }
            }

            if (practiced) {
                Text(
                    if (stepIndex == 0) "Weight adjusted" else "Larger step used",
                    style = MaterialTheme.typography.bodyMedium,
                    color = accent,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            Button(
                onClick = {
                    if (stepIndex == 0) {
                        stepIndex = 1
                        practiced = false
                    } else {
                        onDismiss()
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (stepIndex == 0) "Next" else "Done")
            }
        }
    }
}

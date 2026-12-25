package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import kotlinx.coroutines.delay
import space.sgym.core.designsystem.TabularNumbers
import space.sgym.core.model.WorkoutDraft
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 3-tile control strip mirroring Fast Gym iOS SessionControlStrip:
 * [ Break Timer Tile ] [ Elapsed & Start Time Tile ] [ Finish/Cancel Session Tile ]
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun SessionControlStrip(
    draft: WorkoutDraft,
    isRestActive: Boolean,
    restRemaining: Long,
    selectedBreakDuration: Int,
    onSelectBreakDuration: (Int) -> Unit,
    onToggleBreak: () -> Unit,
    onEnableBreakNotifications: (() -> Unit)? = null,
    onEditStartTime: () -> Unit,
    onEndConfirmed: () -> Unit,
) {
    var showBreakMenu by remember { mutableStateOf(false) }
    var confirmingEnd by remember { mutableStateOf(false) }
    LaunchedEffect(confirmingEnd) {
        if (confirmingEnd) { kotlinx.coroutines.delay(3_000); confirmingEnd = false }
    }
    val endHaptics = LocalHapticFeedback.current
    val elapsedSeconds = produceElapsedSeconds(draft.startedAtMillis)
    val hasExercises = draft.exercises.isNotEmpty()
    val actionLineHeight = 16.sp
    val tileHeight = with(LocalDensity.current) {
        (34.dp + actionLineHeight.toDp() * 2).coerceAtLeast(68.dp)
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // --- 1. Break Timer Tile ---
        Box(modifier = Modifier.weight(1f)) {
            // Tints are blended onto the surface so the tile stays opaque: a translucent
            // container lets the card's elevation shadow show through as an inner box.
            val surface = MaterialTheme.colorScheme.surface
            val breakContainerColor = if (isRestActive && restRemaining < 0) {
                MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.5f).compositeOver(surface)
            } else {
                surface
            }

            Card(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(tileHeight)
                    .combinedClickable(
                        onClickLabel = if (isRestActive) "Reset break timer" else "Start ${formatPresetLabel(selectedBreakDuration)} break",
                        onLongClickLabel = "Choose break length",
                        onClick = onToggleBreak,
                        onLongClick = { showBreakMenu = true },
                    ),
                shape = RoundedCornerShape(20.dp),
                colors = CardDefaults.cardColors(containerColor = breakContainerColor),
                elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 8.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    if (isRestActive) {
                        val timerColor = if (restRemaining < 0) MaterialTheme.colorScheme.error else BREAK_BLUE
                        Text(
                            text = formatRestCountdown(restRemaining),
                            style = MaterialTheme.typography.titleLarge.copy(fontFeatureSettings = TabularNumbers),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Bold,
                            color = timerColor,
                            maxLines = 1,
                        )
                        Text(
                            text = "Reset",
                            style = MaterialTheme.typography.labelSmall,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                    } else {
                        Icon(
                            imageVector = FastIcons.PlayCircle,
                            contentDescription = "Start break",
                            tint = BREAK_BLUE,
                            modifier = Modifier.size(20.dp),
                        )
                        Spacer(Modifier.height(2.dp))
                        Text(
                            text = "${formatPresetLabel(selectedBreakDuration)} break",
                            style = MaterialTheme.typography.labelSmall,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }

            DropdownMenu(
                expanded = showBreakMenu,
                onDismissRequest = { showBreakMenu = false },
            ) {
                REST_PRESETS.forEach { seconds ->
                    DropdownMenuItem(
                        text = { Text(formatPresetLabel(seconds), fontWeight = if (seconds == selectedBreakDuration) FontWeight.Bold else FontWeight.Normal) },
                        onClick = {
                            showBreakMenu = false
                            onSelectBreakDuration(seconds)
                        },
                    )
                }
                if (onEnableBreakNotifications != null) {
                    HorizontalDivider()
                    DropdownMenuItem(
                        text = { Text("Enable break notifications") },
                        onClick = {
                            showBreakMenu = false
                            onEnableBreakNotifications()
                        },
                    )
                }
            }
        }

        // --- 2. Elapsed & Start Time Tile ---
        Card(
            modifier = Modifier
                .weight(1.22f)
                .height(tileHeight)
                .clickable(onClickLabel = "Change session start time", onClick = onEditStartTime),
            shape = RoundedCornerShape(20.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
            elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Text(
                    text = "Started ${formatStartedTime(draft.startedAtMillis)}",
                    style = MaterialTheme.typography.labelSmall,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Bold,
                    color = STARTED_AMBER,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = formatElapsedTime(elapsedSeconds),
                    style = MaterialTheme.typography.titleLarge.copy(fontFeatureSettings = TabularNumbers),
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface,
                    // iOS: one line, shrinking to 74% before it would wrap ("1 hour 57 mins").
                    maxLines = 1,
                    softWrap = false,
                    autoSize = TextAutoSize.StepBased(minFontSize = 14.8.sp, maxFontSize = 20.sp, stepSize = 0.5.sp),
                )
            }
        }

        // --- 3. End / Cancel Session Tile ---
        val endContainerColor = if (confirmingEnd) {
            END_RED.copy(alpha = 0.12f).compositeOver(MaterialTheme.colorScheme.surface)
        } else {
            MaterialTheme.colorScheme.surface
        }

        Card(
            modifier = Modifier
                .weight(1f)
                .height(tileHeight)
                .clickable(
                    onClickLabel = if (confirmingEnd) "Tap again to confirm" else null,
                ) {
                    if (confirmingEnd) {
                        confirmingEnd = false
                        endHaptics.performHapticFeedback(HapticFeedbackType.Confirm)
                        onEndConfirmed()
                    } else {
                        confirmingEnd = true
                        endHaptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                    }
                }
                .testTag("finish"),
            shape = RoundedCornerShape(20.dp),
            colors = CardDefaults.cardColors(containerColor = endContainerColor),
            elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                if (confirmingEnd) {
                    Icon(
                        imageVector = FastIcons.CheckmarkCircleFill,
                        contentDescription = null,
                        tint = END_RED,
                        modifier = Modifier.size(20.dp),
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = "Confirm",
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = END_RED,
                        fontSize = 13.5.sp,
                        modifier = Modifier.semantics {
                            contentDescription = if (hasExercises) "Confirm ending session" else "Confirm cancelling session"
                        },
                    )
                } else if (hasExercises) {
                    Icon(
                        imageVector = FastIcons.StopCircle,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                        modifier = Modifier.size(20.dp),
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = "End Session",
                        textAlign = TextAlign.Center,
                        lineHeight = actionLineHeight,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface,
                        fontSize = 13.5.sp,
                    )
                } else {
                    Icon(
                        imageVector = FastIcons.Xmark,
                        contentDescription = null,
                        tint = END_RED,
                        modifier = Modifier.size(20.dp),
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = "Cancel Session",
                        textAlign = TextAlign.Center,
                        lineHeight = actionLineHeight,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = END_RED,
                        fontSize = 13.5.sp,
                    )
                }
            }
        }
    }
}

@Composable
internal fun produceRestRemaining(endsAt: Long?): Long {
    // Counts down, then keeps going into overtime (-0:01, -0:02, …) until the next break or Reset, like iOS.
    fun secondsLeft(at: Long) = Math.floorDiv(at - System.currentTimeMillis() + 999, 1000L)
    val remaining by produceState(initialValue = endsAt?.let(::secondsLeft) ?: 0L, endsAt) {
        while (endsAt != null) {
            value = secondsLeft(endsAt)
            delay(250)
        }
        value = 0L
    }
    return remaining
}

@Composable
private fun produceElapsedSeconds(startedAtMillis: Long): Long {
    val elapsed by produceState(
        initialValue = ((System.currentTimeMillis() - startedAtMillis) / 1000).coerceAtLeast(0),
        startedAtMillis,
    ) {
        while (true) {
            value = ((System.currentTimeMillis() - startedAtMillis) / 1000).coerceAtLeast(0)
            delay(1000)
        }
    }
    return elapsed
}

private fun formatRestCountdown(seconds: Long): String {
    val absSec = kotlin.math.abs(seconds)
    val mins = absSec / 60
    val secs = absSec % 60
    val formatted = "%d:%02d".format(mins, secs)
    return if (seconds < 0) "-$formatted" else formatted
}

private fun formatPresetLabel(seconds: Int): String {
    return if (seconds % 60 == 0) "${seconds / 60} min" else "${seconds / 60}½ min"
}

private fun formatStartedTime(millis: Long): String {
    if (millis <= 0) return "--"
    val date = Date(millis)
    val formatter = SimpleDateFormat("h:mma", Locale.getDefault())
    return formatter.format(date)
}

private fun formatElapsedTime(seconds: Long): String {
    val hours = seconds / 3600
    val minutes = (seconds % 3600) / 60
    val minuteText = "$minutes ${if (minutes == 1L) "min" else "mins"}"
    return if (hours > 0) "$hours ${if (hours == 1L) "hour" else "hours"} $minuteText" else minuteText
}

private val BREAK_BLUE = Color(0xFF1D8CF8)

private val STARTED_AMBER = Color(0xFFC16D00)

private val END_RED = Color(0xFFF70025)

private val REST_PRESETS = listOf(60, 90, 120, 150, 180, 240, 300)

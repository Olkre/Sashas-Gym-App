package space.sgym.feature.workout

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Info
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import space.sgym.core.data.WorkoutPartner
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.FastIcons
import space.sgym.core.designsystem.NetworkImage
import space.sgym.core.model.DraftExercise

@Composable
internal fun PartnerPhoto(person: WorkoutPartner, size: Dp = 40.dp) {
    NetworkImage(person.imageUrl, null, Modifier.size(size), shape = CircleShape) {
        Avatar(person.name, size = size)
    }
}

@Composable
internal fun ConfirmWorkoutLink(person: WorkoutPartner, linked: Boolean, onConfirm: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (linked) "Add ${person.name}?" else "Link with ${person.name}?") },
        text = { Text("This links their active workout or starts one for them. Everyone can record each other’s sets.") },
        confirmButton = { TextButton(onClick = onConfirm) { Text(if (linked) "Add to workout" else "Link workouts") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

@Composable
private fun GroupTitle(title: String) {
    Text(title, Modifier.padding(start = 8.dp, top = 18.dp, bottom = 6.dp),
        style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PartnerWorkoutDialog(
    viewModel: PartnerWorkoutViewModel,
    exercises: List<DraftExercise>,
    onOpenExercise: (String) -> Unit,
    onOpenMember: (String) -> Unit,
    onOpenCommunity: () -> Unit,
    onDismiss: () -> Unit,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val candidates by viewModel.candidates.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val error by viewModel.error.collectAsStateWithLifecycle()
    DisposableEffect(viewModel) { viewModel.manage(true); onDispose { viewModel.manage(false) } }
    val link = state.link
    val partners = link?.allPartners.orEmpty()
    val linked = partners.isNotEmpty()
    val available = candidates?.filter { user -> partners.none { it.person.id == user.id } }
    var invite by remember(link?.invitation?.id) { mutableStateOf<WorkoutPartner?>(null) }
    var remove by remember(link?.invitation?.id) { mutableStateOf<WorkoutPartner?>(null) }
    var leave by remember(link?.invitation?.id) { mutableStateOf(false) }
    val canInvite = !linked || link?.roomForMore == true
    val capacity = link?.maxParticipants ?: 4
    val leaveLabel = if (partners.size == 1) "Stop linking with ${partners.first().person.name}" else "Leave shared workout"

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
    ) {
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Workout together", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
            IconButton(enabled = !busy, onClick = viewModel::refreshLink) {
                Icon(FastIcons.ArrowClockwise, "Refresh")
            }
            TextButton(onClick = onDismiss) { Text("Done") }
        }
        if (busy || state.loading) LinearProgressIndicator(Modifier.fillMaxWidth())
        LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp)) {
            (error ?: state.error)?.let { message ->
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(message, Modifier.weight(1f), color = MaterialTheme.colorScheme.error)
                        TextButton(onClick = viewModel::retry, enabled = !busy) { Text("Retry") }
                    }
                }
            }
            if (linked) {
                item {
                    GroupTitle("Training together · ${partners.size + 1} of $capacity")
                    Surface(shape = RoundedCornerShape(20.dp)) {
                        Column {
                            partners.forEach { partner ->
                                val person = partner.person
                                ListItem(
                                    modifier = Modifier.clickable { onOpenMember(person.id) },
                                    leadingContent = { PartnerPhoto(person) },
                                    headlineContent = { Text(person.name) },
                                    supportingContent = {
                                        val role = if (partner.isHost) "Started this workout · " else ""
                                        Text(role + if (partner.isActive) "Training" else "Finished")
                                    },
                                    trailingContent = {
                                        if (link?.isHost == true && partners.size > 1) {
                                            TextButton(onClick = { remove = person }, enabled = !busy) {
                                                Text("Remove", color = MaterialTheme.colorScheme.error)
                                            }
                                        } else Icon(FastIcons.ChevronRight, null)
                                    },
                                )
                            }
                            HorizontalDivider(Modifier.padding(horizontal = 16.dp))
                            TextButton(onClick = { leave = true }, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                                Text(leaveLabel, color = MaterialTheme.colorScheme.error)
                            }
                        }
                    }
                }
                val own = exercises.associateBy { it.exerciseId }
                val shared = partners.flatMap { it.exercises }.associateBy { it.exerciseId }
                val ids = (shared.keys + own.keys).toList()
                item { GroupTitle("You & " + partners.joinToString(", ") { it.person.firstName }) }
                if (ids.isEmpty()) item { Text("Add an exercise to start logging sets together.") }
                items(ids, key = { "exercise-$it" }) { id ->
                    val exercise = own[id]
                    val summary = listOf("You " + setCount(exercise)) + partners.map { partner ->
                        val row = partner.exercises.firstOrNull { it.exerciseId == id }
                        partner.person.firstName + " " + setCount(row?.asDraft())
                    }
                    val enabled = partners.any { it.isActive } && !busy
                    Surface(Modifier.padding(bottom = 4.dp), shape = RoundedCornerShape(16.dp)) {
                        ListItem(
                            modifier = Modifier.clickable(enabled = enabled) { onOpenExercise(id) },
                            headlineContent = { Text(exercise?.name ?: shared.getValue(id).exerciseName) },
                            supportingContent = { Text(summary.joinToString(" · ")) },
                            trailingContent = { if (enabled) Icon(FastIcons.ChevronRight, null) },
                        )
                    }
                }
            } else if (!state.loading && state.error == null) {
                item {
                    GroupTitle("Link your workout")
                    Text("Share exercises and keep separate sets. Up to $capacity people can train together.")
                }
            }
            if (canInvite && !state.loading && state.error == null) {
                item {
                    GroupTitle(if (linked) "Add someone" else "Invite someone")
                    if (available == null && error == null) LinearProgressIndicator(Modifier.fillMaxWidth())
                    if (available?.isEmpty() == true) Text("No mutual followers available right now.")
                }
                items(available.orEmpty(), key = { it.id }) { person ->
                    Surface(Modifier.padding(bottom = 4.dp), shape = RoundedCornerShape(16.dp)) {
                        ListItem(
                            modifier = Modifier.clickable(enabled = !busy) { invite = person },
                            leadingContent = { PartnerPhoto(person) },
                            headlineContent = { Text(person.name) },
                            trailingContent = {
                                IconButton(onClick = { onOpenMember(person.id) }) {
                                    Icon(Icons.Default.Info, "View ${person.name}’s profile")
                                }
                            },
                        )
                    }
                }
                item {
                    Text(
                        if (linked) "Everyone needs to follow each other." else "Follow someone and they’ll appear here once they follow you back.",
                        Modifier.padding(8.dp), style = MaterialTheme.typography.bodySmall,
                    )
                    if (!linked) TextButton(onClick = onOpenCommunity) {
                        Icon(FastIcons.Person2, null)
                        Spacer(Modifier.width(8.dp))
                        Text("Find people to follow")
                    }
                }
            }
        }
    }

    invite?.takeIf { canInvite && it in available.orEmpty() }?.let { person ->
        ConfirmWorkoutLink(person, linked, onConfirm = { invite = null; viewModel.invite(person) }, onDismiss = { invite = null })
    }
    if (leave || remove != null) {
        val target = remove
        val action = if (target != null) "Remove" else if (partners.size == 1) "Stop linking" else "Leave"
        fun dismiss() { leave = false; remove = null }
        AlertDialog(
            onDismissRequest = ::dismiss,
            title = { Text(if (target == null) "$leaveLabel?" else "Remove ${target.name}?") },
            text = { Text("Everyone keeps their recorded sets and workouts.") },
            confirmButton = {
                TextButton(onClick = { dismiss(); viewModel.unlink(target?.id) }) {
                    Text(action, color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = ::dismiss) { Text("Cancel") } },
        )
    }
}

private fun setCount(exercise: DraftExercise?): String = when (val count = exercise?.sets?.count { it.metrics.hasWork }) {
    null -> "not added"
    1 -> "1 set"
    else -> "$count sets"
}

package space.sgym.feature.coach

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.result.PickVisualMediaRequest
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AssistChip
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextFieldDefaults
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import space.sgym.core.model.CoachActivityStep
import space.sgym.core.model.CoachMessage
import space.sgym.core.model.CoachRole
import space.sgym.core.model.CoachStepStatus
import space.sgym.core.model.CoachThread
import space.sgym.core.model.WeightUnit

/** Same starters as iOS (`CoachSuggestedPrompts`), minus the UI demo. */
private val SUGGESTED_PROMPTS = listOf(
    "What should I train today?",
    "How am I progressing?",
    "Show my weekly targets",
    "Which muscles need more work?",
    "Give me a recovery plan",
)

@Composable
fun CoachScreen(
    onOpenSession: (String) -> Unit,
    onOpenOneRepMax: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
    initialPrompt: String? = null,
    viewModel: CoachViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val unit by viewModel.weightUnit.collectAsStateWithLifecycle()
    var sentInitial by rememberSaveable(initialPrompt) { mutableStateOf(false) }
    LaunchedEffect(initialPrompt) {
        if (!sentInitial && !initialPrompt.isNullOrBlank()) {
            sentInitial = true
            viewModel.newChat()
            viewModel.send(initialPrompt)
        }
    }
    CoachContent(
        state = state,
        unit = unit,
        onSend = viewModel::send,
        onStop = viewModel::stop,
        onNewChat = viewModel::newChat,
        onSelectModel = viewModel::selectModel,
        onOpenThread = viewModel::openThread,
        onDeleteThread = viewModel::deleteThread,
        onOpenSession = onOpenSession,
        onAttach = viewModel::attach,
        onRemoveAttachment = viewModel::removeAttachment,
        onOpenOneRepMax = onOpenOneRepMax,
        onOpenPlans = onOpenPlans,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CoachContent(
    state: CoachUiState,
    unit: WeightUnit,
    onSend: (String) -> Unit,
    onStop: () -> Unit,
    onNewChat: () -> Unit,
    onSelectModel: (String) -> Unit,
    onOpenThread: (CoachThread) -> Unit,
    onDeleteThread: (CoachThread) -> Unit,
    onOpenSession: (String) -> Unit,
    onAttach: (android.net.Uri, Boolean) -> Unit = { _, _ -> },
    onRemoveAttachment: (String) -> Unit = {},
    onOpenOneRepMax: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
) {
    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        uri?.let { onAttach(it, true) }
    }
    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { onAttach(it, false) }
    }
    var attachmentMenu by remember { mutableStateOf(false) }
    var toolsMenu by remember { mutableStateOf(false) }
    var draft by rememberSaveable { mutableStateOf("") }
    var showThreads by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val send = { text: String ->
        if (!state.isSending && state.attachments.none { it.reading || it.error != null } &&
            runCatching { space.sgym.core.model.CoachAttachments.combine(text, state.attachments).text.isNotBlank() }.getOrDefault(false)) {
            onSend(text)
            draft = ""
        }
    }

    // Follow the answer as it streams in.
    val last = state.messages.lastOrNull()
    LaunchedEffect(state.messages.size, last?.content?.length, last?.activity?.size) {
        if (state.messages.isNotEmpty()) listState.animateScrollToItem(state.messages.lastIndex)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { ModelPicker(state, onSelectModel) },
                actions = {
                    IconButton(onClick = { showThreads = true }, modifier = Modifier.testTag("coach_threads")) {
                        Icon(FastIcons.ListBullet, contentDescription = "Chats")
                    }
                    IconButton(onClick = onNewChat, enabled = state.messages.isNotEmpty(), modifier = Modifier.testTag("coach_new")) {
                        Icon(FastIcons.Pencil, contentDescription = "New chat")
                    }
                    // Tools that sit beside Coach, like iOS Coach's menu.
                    Box {
                        IconButton(onClick = { toolsMenu = true }, modifier = Modifier.testTag("coach_more")) {
                            Icon(FastIcons.Ellipsis, contentDescription = "More")
                        }
                        DropdownMenu(expanded = toolsMenu, onDismissRequest = { toolsMenu = false }) {
                            DropdownMenuItem(
                                text = { Text("1RM calculator") },
                                onClick = { toolsMenu = false; onOpenOneRepMax() },
                                modifier = Modifier.testTag("coach_one_rep_max"),
                            )
                        }
                    }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding).imePadding()) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
                if (state.messages.isEmpty()) {
                    EmptyCoach(Modifier.align(Alignment.Center))
                } else {
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                        modifier = Modifier.fillMaxSize().testTag("coach_messages"),
                    ) {
                        items(state.messages, key = { it.id }) { message ->
                            val isLast = message.id == last?.id
                            if (message.role == CoachRole.USER) {
                                UserBubble(message.content, message.attachmentNames)
                            } else {
                                AssistantMessage(
                                    message = message,
                                    isStreaming = isLast && state.isSending,
                                    unit = unit,
                                    showFollowUps = isLast && !state.isSending,
                                    onFollowUp = send,
                                    onOpenSession = onOpenSession,
                                    onOpenPlans = onOpenPlans,
                                )
                            }
                        }
                    }
                }
            }
            AnimatedVisibility(state.error != null) {
                ErrorBanner(state.error.orEmpty(), state.retryText?.let { { send(it) } })
            }
            if (state.messages.isEmpty() && !state.isSending) {
                Row(
                    Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    SUGGESTED_PROMPTS.forEach { prompt -> SuggestionChip(onClick = { send(prompt) }, label = { Text(prompt) }) }
                }
            }
            if (state.attachments.isNotEmpty()) {
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.attachments.forEach { attachment ->
                        AssistChip(onClick = { onRemoveAttachment(attachment.id) }, leadingIcon = {
                            val preview = remember(attachment.id, attachment.preview) {
                                attachment.preview?.let { android.graphics.BitmapFactory.decodeByteArray(it, 0, it.size) }
                            }
                            preview?.let { bitmap ->
                                androidx.compose.foundation.Image(bitmap = bitmap.asImageBitmap(), contentDescription = "Screenshot preview",
                                    modifier = Modifier.size(36.dp), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                            }
                        }, label = {
                            Column {
                                Text("${attachment.name} ×", maxLines = 1)
                                Text(when {
                                    attachment.reading -> "Reading…"
                                    attachment.error != null -> attachment.error.orEmpty()
                                    else -> "${attachment.text?.length ?: 0} characters"
                                }, style = MaterialTheme.typography.labelSmall, maxLines = 2)
                            }
                        })
                    }
                }
                Text("Tap an attachment to remove it. Only extracted text is sent.", Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.bodySmall)
            }
            val combined = runCatching { space.sgym.core.model.CoachAttachments.combine(draft, state.attachments) }.getOrNull()
            if (combined?.truncated == true) Text("Attachments will be shortened to fit this message.", Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.bodySmall)
            if (draft.length > space.sgym.core.model.CoachAttachments.MESSAGE_LIMIT) Text("Message is too long.", Modifier.padding(horizontal = 16.dp), color = MaterialTheme.colorScheme.error)
            Composer(
                text = draft,
                onTextChange = { draft = it },
                isSending = state.isSending,
                onSend = { send(draft) },
                onStop = onStop,
                canSend = combined?.text?.isNotBlank() == true && state.attachments.none { it.reading || it.error != null },
                attachmentButton = {
                    Box {
                        IconButton(onClick = { attachmentMenu = true }, enabled = !state.isSending && state.attachments.size < space.sgym.core.model.CoachAttachments.MAX_ATTACHMENTS) {
                            Icon(FastIcons.Plus, contentDescription = "Attach screenshot or file")
                        }
                        DropdownMenu(expanded = attachmentMenu, onDismissRequest = { attachmentMenu = false }) {
                            DropdownMenuItem(text = { Text("Screenshot or photo") }, onClick = {
                                attachmentMenu = false
                                photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                            })
                            DropdownMenuItem(text = { Text("Text file") }, onClick = {
                                attachmentMenu = false
                                filePicker.launch(arrayOf("text/*", "application/json", "application/csv"))
                            })
                        }
                    }
                },
            )
        }
    }

    if (showThreads) {
        ModalBottomSheet(onDismissRequest = { showThreads = false }) {
            ThreadList(
                threads = state.threads,
                currentId = state.threadId,
                onOpen = { onOpenThread(it); showThreads = false },
                onDelete = onDeleteThread,
            )
        }
    }
}

@Composable
private fun ModelPicker(state: CoachUiState, onSelect: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.clickable(enabled = !state.isSending) { open = true }.padding(vertical = 4.dp).testTag("coach_model"),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column {
                Text("Coach", style = MaterialTheme.typography.titleLarge)
                Text(
                    state.model?.label ?: state.modelId,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Icon(FastIcons.ChevronUpDown, contentDescription = "Choose model")
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            state.models.forEach { model ->
                DropdownMenuItem(
                    text = { Text(model.label) },
                    onClick = { onSelect(model.id); open = false },
                    trailingIcon = { if (model.id == state.modelId) Icon(FastIcons.Checkmark, contentDescription = null) },
                )
            }
        }
    }
}

@Composable
private fun EmptyCoach(modifier: Modifier) {
    Column(modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(
            Modifier.size(56.dp).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Icon(CoachIcon, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(28.dp))
        }
        Text("SGym Coach", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(
            "Ask about your training, progress, or next workout.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun UserBubble(text: String, attachments: List<String>) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
        Surface(
            color = MaterialTheme.colorScheme.primary,
            contentColor = MaterialTheme.colorScheme.onPrimary,
            shape = RoundedCornerShape(20.dp, 20.dp, 6.dp, 20.dp),
            modifier = Modifier.widthIn(max = 300.dp),
        ) {
            Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (attachments.isNotEmpty()) Text("Attached: ${attachments.joinToString(", ")}", style = MaterialTheme.typography.labelMedium)
                if (text.isNotBlank()) Text(text, style = MaterialTheme.typography.bodyLarge)
            }
        }
    }
}

@Composable
private fun AssistantMessage(
    message: CoachMessage,
    isStreaming: Boolean,
    unit: WeightUnit,
    showFollowUps: Boolean,
    onFollowUp: (String) -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenPlans: () -> Unit,
) {
    val parts = remember(message.content, isStreaming) { parseCoachContent(message.content, isStreaming) }
    Column(Modifier.fillMaxWidth().testTag("coach_answer"), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (message.activity.isNotEmpty()) ActivityList(message.activity)
        if (parts.isEmpty() && isStreaming) Thinking()
        parts.forEach { part ->
            when (part) {
                is CoachPart.Text -> MarkdownText(part.text)
                is CoachPart.Pending -> PendingCard()
                is CoachPart.Card -> CoachCard(part.type, part.data, unit, onOpenSession, onOpenPlans)
            }
        }
        if (showFollowUps && message.followUps.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                message.followUps.forEach { AssistChip(onClick = { onFollowUp(it) }, label = { Text(it, maxLines = 2) }) }
            }
        }
    }
}

@Composable
private fun ActivityList(steps: List<CoachActivityStep>) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        steps.forEach { step ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                when (step.status) {
                    CoachStepStatus.RUNNING -> CircularProgressIndicator(Modifier.size(12.dp), strokeWidth = 1.5.dp)
                    CoachStepStatus.DONE -> Icon(FastIcons.Checkmark, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.primary)
                    CoachStepStatus.ERROR -> Icon(FastIcons.Warning, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.error)
                }
                Text(step.title, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun Thinking() {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp)
        Text("Thinking…", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun PendingCard() {
    Surface(
        shape = RoundedCornerShape(18.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
        modifier = Modifier.fillMaxWidth().heightIn(min = 72.dp),
    ) {
        Box(contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp) }
    }
}

@Composable
private fun MarkdownText(text: String) {
    val blocks = remember(text) { parseMarkdown(text) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        blocks.forEach { block ->
            when (block) {
                is MdBlock.Paragraph -> Text(block.text, style = MaterialTheme.typography.bodyLarge)
                is MdBlock.Heading -> Text(
                    block.text,
                    style = if (block.level <= 2) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(top = 4.dp),
                )
                is MdBlock.Bullet -> Row(Modifier.padding(start = (block.indent * 16).dp)) {
                    Text(block.marker, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.width(22.dp))
                    Text(block.text, style = MaterialTheme.typography.bodyLarge)
                }
                is MdBlock.Chart -> CoachChart(block.chart)
                is MdBlock.Code -> Surface(shape = RoundedCornerShape(10.dp), color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                    Text(
                        block.text,
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                    )
                }
                MdBlock.Rule -> HorizontalDivider(Modifier.padding(vertical = 4.dp))
            }
        }
    }
}

@Composable
private fun ErrorBanner(message: String, onRetry: (() -> Unit)?) {
    Surface(
        color = MaterialTheme.colorScheme.errorContainer,
        contentColor = MaterialTheme.colorScheme.onErrorContainer,
        shape = RoundedCornerShape(14.dp),
        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
    ) {
        Row(Modifier.padding(start = 14.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(message, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f).padding(vertical = 10.dp))
            if (onRetry != null) TextButton(onClick = onRetry) { Text("Retry") }
        }
    }
}

@Composable
private fun Composer(
    text: String, onTextChange: (String) -> Unit, isSending: Boolean, onSend: () -> Unit, onStop: () -> Unit,
    canSend: Boolean, attachmentButton: @Composable () -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        attachmentButton()
        OutlinedTextField(
            value = text,
            onValueChange = onTextChange,
            placeholder = { Text("Ask SGym…") },
            modifier = Modifier.weight(1f).testTag("coach_input"),
            shape = RoundedCornerShape(24.dp),
            maxLines = 5,
            colors = TextFieldDefaults.colors(
                focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
            ),
        )
        if (isSending) {
            FilledIconButton(onClick = onStop, modifier = Modifier.size(52.dp).testTag("coach_stop")) {
                Icon(FastIcons.Xmark, contentDescription = "Stop")
            }
        } else {
            FilledIconButton(
                onClick = onSend,
                enabled = canSend,
                modifier = Modifier.size(52.dp).testTag("coach_send"),
            ) {
                Icon(FastIcons.ArrowUpCircleFill, contentDescription = "Send")
            }
        }
    }
}

private val threadDate = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)

@Composable
private fun ThreadList(threads: List<CoachThread>, currentId: String, onOpen: (CoachThread) -> Unit, onDelete: (CoachThread) -> Unit) {
    Column(Modifier.padding(bottom = 24.dp)) {
        Text("Chats", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
        if (threads.isEmpty()) {
            Text(
                "Your conversations with Coach are saved on this phone.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 16.dp),
            )
        }
        LazyColumn {
            items(threads, key = { it.id }) { thread ->
                ListItem(
                    modifier = Modifier.clickable { onOpen(thread) },
                    colors = ListItemDefaults.colors(
                        containerColor = if (thread.id == currentId) MaterialTheme.colorScheme.secondaryContainer else androidx.compose.ui.graphics.Color.Transparent,
                    ),
                    headlineContent = { Text(thread.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    supportingContent = {
                        val date = Instant.ofEpochMilli(thread.updatedAt).atZone(ZoneId.systemDefault()).format(threadDate)
                        Text("$date · ${thread.messages.count { it.role == CoachRole.USER }} questions")
                    },
                    trailingContent = {
                        IconButton(onClick = { onDelete(thread) }) { Icon(FastIcons.Trash, contentDescription = "Delete chat") }
                    },
                )
            }
        }
        Spacer(Modifier.size(8.dp))
    }
}


@Composable
private fun CoachChart(chart: XYChart) {
    val colors = listOf(MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.secondary, MaterialTheme.colorScheme.tertiary)
    val values = chart.series.flatMap { it.values }
    val low = chart.range?.start ?: minOf(0f, values.min())
    val high = chart.range?.endInclusive ?: maxOf(1f, values.max())
    Column(Modifier.fillMaxWidth().semantics { contentDescription = chart.accessibility }.padding(8.dp)) {
        if (chart.title.isNotEmpty()) Text(chart.title, style = MaterialTheme.typography.titleSmall)
        if (chart.yLabel.isNotEmpty()) Text(chart.yLabel, style = MaterialTheme.typography.labelSmall)
        Canvas(Modifier.fillMaxWidth().height(180.dp)) {
            val bottom = size.height - 8.dp.toPx(); val top = 12.dp.toPx(); val step = size.width / chart.labels.size
            fun x(i: Int) = step * (i + .5f)
            fun y(v: Float) = bottom - (v - low) / (high - low) * (bottom - top)
            chart.series.forEachIndexed { si, series ->
                val color = colors[si % colors.size]
                if (series.kind == "bar") series.values.forEachIndexed { i, v ->
                    val valueY = y(v); drawRect(color.copy(alpha = (1f - si * .15f).coerceAtLeast(.4f)), Offset(x(i) - step * .2f + si * 3.dp.toPx(), minOf(valueY, bottom)), Size(step * .35f, kotlin.math.abs(bottom - valueY)))
                } else {
                    val path = Path(); series.values.forEachIndexed { i, v -> if (i == 0) path.moveTo(x(i), y(v)) else path.lineTo(x(i), y(v)) }
                    drawPath(path, color, style = androidx.compose.ui.graphics.drawscope.Stroke(width = 3.dp.toPx()))
                    series.values.forEachIndexed { i, v -> drawCircle(color, 3.dp.toPx(), Offset(x(i), y(v))) }
                }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceAround) { chart.labels.forEach { Text(it, style = MaterialTheme.typography.labelSmall, maxLines = 1, modifier = Modifier.weight(1f)) } }
        Text("$low – $high", style = MaterialTheme.typography.labelSmall)
    }
}

package space.sgym.feature.workout

import android.content.Context
import android.os.Build
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.abs
import space.sgym.core.designsystem.FastIcons
import space.sgym.core.model.WeightUnit

private fun number(value: Double) = value.toString().removeSuffix(".0")

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlateEditor(
    original: Double,
    unit: WeightUnit,
    exerciseId: String? = null,
    smith: Boolean = false,
    onDismiss: () -> Unit,
    onUse: (Double) -> Unit,
) {
    val context = LocalContext.current
    val prefs = remember(context) { context.getSharedPreferences("workout", Context.MODE_PRIVATE) }
    val saver = listSaver<PlateLoad, DoubleArray>(
        save = { load ->
            listOf(doubleArrayOf(load.bar), load.pairs.toDoubleArray()) + load.history.map { it.toDoubleArray() }
        },
        restore = { PlateLoad(unit, it[0].single(), it[1].toList(), it.drop(2).map { row -> row.toList() }) },
    )
    var load by rememberSaveable(unit, exerciseId, smith, stateSaver = saver) {
        mutableStateOf(
            PlateLoad.preview(
                unit = unit,
                displayed = original,
                preferredBar = PlateBarStore.preferredBar(prefs, unit, smith, exerciseId),
                smith = smith,
            ),
        )
    }
    var customBarPrompt by remember { mutableStateOf(false) }
    var customBarText by remember { mutableStateOf("") }
    val view = LocalView.current
    fun feel(kind: PlateHaptic) { view.performHapticFeedback(kind.constant(Build.VERSION.SDK_INT)) }
    fun change(next: PlateLoad, kind: PlateHaptic?) {
        if (kind != null) feel(kind)
        load = next
    }
    fun weight(value: Double) = "${number(value)} ${unit.symbol}"
    val colors = MaterialTheme.colorScheme
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceContainer,
    ) {
        Column(
            Modifier.widthIn(max = 440.dp).fillMaxWidth().align(Alignment.CenterHorizontally)
                .padding(start = 20.dp, end = 20.dp, bottom = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onDismiss) { Text("Cancel") }
                Box {
                    var menu by remember { mutableStateOf(false) }
                    FilledTonalButton(onClick = { menu = true }, contentPadding = PaddingValues(horizontal = 12.dp)) {
                        Text(if (load.bar == 0.0) "No bar" else "${weight(load.bar)} bar")
                        Icon(FastIcons.ChevronDown, null, Modifier.padding(start = 4.dp).size(14.dp))
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        load.bars.forEach { bar ->
                            DropdownMenuItem(
                                text = { Text(if (bar == 0.0) "No bar" else weight(bar)) },
                                leadingIcon = { if (bar == load.bar) Icon(FastIcons.Checkmark, "Selected") },
                                enabled = load.canSelect(bar),
                                onClick = { menu = false; change(load.selectBar(bar), null) },
                            )
                        }
                        HorizontalDivider()
                        DropdownMenuItem(
                            text = { Text(if (load.isCustomBar) "Custom (${weight(load.bar)})…" else "Custom…") },
                            leadingIcon = {
                                if (load.isCustomBar) Icon(FastIcons.Checkmark, "Selected")
                                else Icon(FastIcons.Pencil, null)
                            },
                            onClick = {
                                menu = false
                                customBarText = ""
                                customBarPrompt = true
                            },
                        )
                    }
                }
                TextButton(enabled = load.pairs.isNotEmpty(), onClick = { change(load.clear(), PlateHaptic.CLEAR) }) { Text("Clear") }
            }
            Column(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(weight(load.total), fontSize = 46.sp, lineHeight = 54.sp, fontWeight = FontWeight.Bold)
                Text("${weight(load.side)} per side", color = colors.onSurfaceVariant)
                Barbell(load) { change(load.remove(it), PlateHaptic.REMOVE) }
                Text(
                    if (load.pairs.isEmpty()) "Tap a plate to add one to each side" else "Tap a plate on the bar to take it off",
                    style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant,
                )
                repeat(2) { row ->
                    Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        repeat(4) { column ->
                            val index = row * 4 + column
                            val size = load.sizes.getOrNull(index)
                            Box(Modifier.weight(1f).aspectRatio(1f), contentAlignment = Alignment.Center) {
                                if (size != null) {
                                    PlateButton(load, size, index, ::change)
                                } else {
                                    Surface(
                                        onClick = { change(load.undo(), PlateHaptic.UNDO) }, enabled = load.canUndo,
                                        shape = CircleShape, color = colors.surface, modifier = Modifier.fillMaxSize(0.82f),
                                    ) {
                                        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                                            Icon(FastIcons.Undo, null, Modifier.size(18.dp))
                                            Text("Undo", style = MaterialTheme.typography.labelSmall)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
            }
            if (original > 0 && abs(original - load.total) > 0.005) {
                Text("Current set · ${weight(original)}", style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
            }
            Button(
                onClick = {
                    PlateBarStore.savePreferredBar(prefs, load.bar, unit, smith, exerciseId)
                    feel(PlateHaptic.USE)
                    onUse(load.total)
                },
                colors = ButtonDefaults.buttonColors(containerColor = RULER_ACCENT, contentColor = Color.White),
                modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp),
            ) {
                Text("Use ${weight(load.total)}", style = MaterialTheme.typography.titleMedium)
            }
        }
    }
    if (customBarPrompt) {
        val parsed = PlateLoad.parseBarInput(customBarText)
        val valid = parsed != null && load.canSelect(parsed)
        AlertDialog(
            onDismissRequest = { customBarPrompt = false },
            title = { Text("Custom bar weight") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Enter a weight from 0 to ${weight(load.maxCustomBar)}.")
                    OutlinedTextField(
                        value = customBarText,
                        onValueChange = { customBarText = it },
                        placeholder = { Text(weight(load.bar)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = valid,
                    onClick = {
                        if (parsed != null && load.canSelect(parsed)) {
                            change(load.selectBar(parsed), null)
                            customBarPrompt = false
                        }
                    },
                ) { Text("Set") }
            },
            dismissButton = { TextButton(onClick = { customBarPrompt = false }) { Text("Cancel") } },
        )
    }
}

private val red = Color(0xFFAD2126)
private val blue = Color(0xFF17408C)
private val yellow = Color(0xFFE6AB2E)
private val green = Color(0xFF1A6645)
private val steel = Color(0xFFB5B9BF)
private val metal = listOf(Color(0xFF565962), Color.White, steel, Color(0xFF63666D), Color(0xFFE6E8EB))
private val lbColors = listOf(blue, yellow, green, red, Color(0xFF333439), steel, steel)
private val kgColors = listOf(red, blue, yellow, green, Color(0xFF333439), steel, steel)
private fun PlateLoad.color(rank: Int) = (if (unit == WeightUnit.LB) lbColors else kgColors)[rank]

@Composable
private fun PlateButton(load: PlateLoad, size: Double, rank: Int, change: (PlateLoad, PlateHaptic) -> Unit) {
    val color = load.color(rank)
    val ink = if (color == steel || color == yellow) Color.Black.copy(alpha = 0.8f) else Color.White
    val count = load.pairs.count { it == size }
    val enabled = load.canAdd(size)
    val surface = MaterialTheme.colorScheme.surfaceContainer
    val label = "${number(size)} ${load.unit.symbol}"
    val add = "Add $label to each side"
    val remove = "Remove $label from each side"
    var menu by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val scale = when (rank) { 4 -> 0.9f; 5 -> 0.82f; 6 -> 0.76f; else -> 1f }
        BoxWithConstraints(
            Modifier.fillMaxSize(scale).alpha(if (enabled) 1f else 0.4f).clip(CircleShape)
                .combinedClickable(role = Role.Button, onLongClick = { menu = true }) {
                    if (enabled) change(load.add(size), PlateHaptic.ADD) else change(load, PlateHaptic.BLOCKED)
                }
                .clearAndSetSemantics {
                    contentDescription = add
                    stateDescription = "$count per side"
                    if (!enabled) disabled()
                },
            contentAlignment = Alignment.Center,
        ) {
            Canvas(Modifier.fillMaxSize()) {
                val r = this.size.minDimension / 2
                val light = lerp(color, Color.White, 0.24f)
                val dark = lerp(color, Color.Black, 0.55f)
                drawCircle(Brush.linearGradient(listOf(light, color, dark)))
                drawCircle(Brush.verticalGradient(if (color == steel) metal else listOf(dark, color, light)), r * 0.92f)
                drawCircle(Brush.linearGradient(listOf(light, color, dark)), r * 0.86f)
                drawCircle(dark, r * 0.41f, style = Stroke(r * 0.035f))
                drawCircle(Brush.linearGradient(metal), r * 0.32f)
                drawCircle(Color(0xFF26272A), r * 0.21f)
                drawCircle(surface, r * 0.16f)
            }
            Text(number(size), Modifier.offset(y = -maxWidth * 0.30f), color = ink,
                fontWeight = FontWeight.Black, fontSize = maxOf(11f, maxWidth.value * 0.17f).sp)
            Text(load.unit.symbol.uppercase(), Modifier.offset(y = maxWidth * 0.30f), color = ink,
                fontWeight = FontWeight.Bold, letterSpacing = 1.sp, fontSize = 8.sp)
        }
        if (count > 0) {
            Surface(Modifier.align(Alignment.TopEnd), shape = CircleShape, color = RULER_ACCENT) {
                Text("$count", Modifier.padding(horizontal = 6.dp, vertical = 2.dp), color = Color.White, style = MaterialTheme.typography.labelSmall)
            }
            Surface(
                onClick = { change(load.remove(size), PlateHaptic.REMOVE) },
                modifier = Modifier.align(Alignment.TopStart).offset((-6).dp, (-6).dp).size(34.dp),
                shape = CircleShape, color = MaterialTheme.colorScheme.surfaceContainerHighest,
                shadowElevation = 2.dp,
            ) {
                Icon(FastIcons.Minus, remove, Modifier.padding(10.dp))
            }
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text(add) }, enabled = enabled, onClick = { menu = false; change(load.add(size), PlateHaptic.ADD) })
            DropdownMenuItem(text = { Text(remove) }, enabled = count > 0, onClick = { menu = false; change(load.remove(size), PlateHaptic.REMOVE) })
        }
    }
}

private val heights = listOf(1f, 1f, 1f, 0.8f, 0.64f, 0.5f, 0.43f)
private val thickness = listOf(1f, 0.86f, 0.72f, 0.56f, 0.42f, 0.26f, 0.22f)

@Composable
private fun Barbell(load: PlateLoad, onRemove: (Double) -> Unit) {
    val ranks = remember(load.pairs) { load.pairs.map(load.sizes::indexOf).sorted() }
    val previousCount = remember { mutableIntStateOf(ranks.size) }
    val slide = remember { Animatable(0f) }
    LaunchedEffect(load.pairs) {
        val added = ranks.size > previousCount.intValue
        previousCount.intValue = ranks.size
        slide.snapTo(if (added) 1f else 0f)
        if (added) slide.animateTo(0f, spring(dampingRatio = 0.8f, stiffness = 380f))
    }
    val addedIndex = ranks.lastIndexOf(load.sizes.indexOf(load.pairs.lastOrNull() ?: 0.0))
    val remove by rememberUpdatedState(onRemove)
    BoxWithConstraints(Modifier.fillMaxWidth().padding(vertical = 14.dp).height(124.dp)) {
        val sleeve = constraints.maxWidth * 0.31f
        val density = androidx.compose.ui.platform.LocalDensity.current
        val room = sleeve - with(density) { 20.dp.toPx() }
        val gap = minOf(with(density) { 0.6.dp.toPx() }, room * 0.16f / ranks.size.coerceAtLeast(1))
        val units = ranks.sumOf { thickness[it].toDouble() }.toFloat().coerceAtLeast(1f)
        val unit = minOf(with(density) { 22.dp.toPx() }, (room - gap * ranks.size) / units)
        val start = constraints.maxWidth - sleeve
        val first = start + with(density) { 10.dp.toPx() }
        Canvas(Modifier.fillMaxSize().pointerInput(ranks, first, unit) {
            detectTapGestures { tap ->
                val x = size.width / 2f + abs(tap.x - size.width / 2f)
                var left = first
                for (rank in ranks) {
                    val right = left + thickness[rank] * unit
                    if (x in left..right && abs(tap.y - size.height / 2f) <= size.height * heights[rank] / 2f) {
                        remove(load.sizes[rank])
                        break
                    }
                    left = right + gap
                }
            }
        }) {
            fun cylinder(left: Float, width: Float, height: Float, colors: List<Color>) {
                val top = center.y - height / 2
                drawRoundRect(Brush.verticalGradient(colors, top, top + height),
                    Offset(left, top), Size(width, height), CornerRadius(minOf(width * 0.3f, 3.dp.toPx())))
            }
            cylinder(0f, size.width, 9.dp.toPx(), metal)
            for (direction in listOf(-1f, 1f)) {
                scale(direction, 1f) {
                    cylinder(start, sleeve, 17.dp.toPx(), metal)
                    cylinder(start, 9.dp.toPx(), 32.dp.toPx(), metal)
                    var x = first
                    ranks.forEachIndexed { index, rank ->
                        val width = unit * thickness[rank]
                        val base = load.color(rank)
                        val dark = lerp(base, Color.Black, 0.52f)
                        val light = lerp(base, Color.White, 0.28f)
                        val edge = if (base == steel) metal else listOf(dark, light, base, base, dark)
                        val left = x + if (index == addedIndex) 48.dp.toPx() * slide.value else 0f
                        cylinder(left, width, size.height * heights[rank], edge)
                        x += width + gap
                    }
                }
            }
        }
    }
}

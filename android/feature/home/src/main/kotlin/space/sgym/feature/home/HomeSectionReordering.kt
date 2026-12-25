package space.sgym.feature.home

import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.dp

@Composable
internal fun rememberHomeSectionReordering(
    listState: LazyListState,
    order: List<HomeSection>,
    visibleSections: Set<HomeSection>,
    onSave: (List<HomeSection>) -> Unit,
): HomeSectionReordering {
    val haptics = LocalHapticFeedback.current
    val edge = with(LocalDensity.current) { 64.dp.toPx() }
    val save by rememberUpdatedState(onSave)
    val state = remember(listState) { HomeSectionReordering(listState) }
    state.savedOrder = order
    state.visibleSections = visibleSections
    LaunchedEffect(order) {
        if (state.pendingOrder == order) state.pendingOrder = null
    }
    LaunchedEffect(state.dragged) {
        if (state.dragged == null) return@LaunchedEffect
        var lastFrame = withFrameNanos { it }
        while (state.dragged != null) {
            val frame = withFrameNanos { it }
            val seconds = ((frame - lastFrame) / 1_000_000_000f).coerceAtMost(0.05f)
            lastFrame = frame
            val distance = state.edgeScroll(edge) * seconds
            if (distance != 0f) {
                val consumed = listState.scrollBy(distance)
                if (consumed != 0f) state.moveAcrossNeighbor(consumed > 0f)
            }
        }
    }
    state.gestureModifier = Modifier.pointerInput(state, haptics) {
        detectDragGesturesAfterLongPress(
            onDragStart = { if (state.start(it.y)) haptics.performHapticFeedback(HapticFeedbackType.LongPress) },
            onDrag = { change, drag -> change.consume(); state.dragBy(drag.y) },
            onDragEnd = { state.finish()?.let(save) },
            onDragCancel = { state.cancel() },
        )
    }
    return state
}

internal class HomeSectionReordering(private val list: LazyListState) {
    var savedOrder: List<HomeSection> = HomeSection.DEFAULT_ORDER
    var visibleSections: Set<HomeSection> = emptySet()
    var pendingOrder by mutableStateOf<List<HomeSection>?>(null)
    var gestureModifier: Modifier = Modifier

    private var dragOrder by mutableStateOf<List<HomeSection>?>(null)
    val order: List<HomeSection> get() = dragOrder ?: pendingOrder ?: savedOrder
    var dragged by mutableStateOf<HomeSection?>(null)
        private set

    private var pointerY by mutableStateOf(0f)
    private var grabOffset = 0f
    private var draggedSize = 0
    private val layout get() = list.layoutInfo
    private val desiredTop get() = pointerY + layout.viewportStartOffset - grabOffset

    fun start(y: Float): Boolean {
        val position = y + layout.viewportStartOffset
        val item = layout.visibleItemsInfo.firstOrNull { position >= it.offset && position < it.offset + it.size }
            ?: return false
        val section = visibleSections.firstOrNull { it.key == item.key } ?: return false
        dragOrder = order
        dragged = section
        pointerY = y
        grabOffset = position - item.offset
        draggedSize = item.size
        return true
    }

    fun dragBy(delta: Float) {
        if (dragged == null || delta == 0f) return
        pointerY += delta
        moveAcrossNeighbor(delta > 0f)
    }

    fun moveAcrossNeighbor(down: Boolean) {
        val section = dragged ?: return
        val neighbor = neighbor(section, down) ?: return
        val item = layout.visibleItemsInfo.firstOrNull { it.key == neighbor.key } ?: return
        val threshold = minOf(item.size / 2f, draggedSize / 2f)
        val crosses = if (down) desiredTop + draggedSize > item.offset + threshold
        else desiredTop < item.offset + item.size - threshold
        if (crosses) dragOrder = order.moving(section, neighbor)
    }

    fun neighbor(section: HomeSection, down: Boolean): HomeSection? {
        val shown = order.filter { it in visibleSections }
        val index = shown.indexOf(section)
        return if (index < 0) null else shown.getOrNull(index + if (down) 1 else -1)
    }

    fun move(section: HomeSection, neighbor: HomeSection): List<HomeSection> =
        order.moving(section, neighbor).also { pendingOrder = it }

    fun translation(section: HomeSection): Float {
        if (section != dragged) return 0f
        val item = layout.visibleItemsInfo.firstOrNull { it.key == section.key } ?: return 0f
        return desiredTop - item.offset
    }

    fun edgeScroll(edge: Float): Float {
        val height = layout.viewportEndOffset - layout.viewportStartOffset
        val speed = edge * 10
        return when {
            pointerY < edge -> -speed * ((edge - pointerY) / edge).coerceIn(0f, 1f)
            pointerY > height - edge -> speed * ((pointerY - height + edge) / edge).coerceIn(0f, 1f)
            else -> 0f
        }
    }

    fun finish(): List<HomeSection>? {
        val committed = dragOrder?.takeIf { it != (pendingOrder ?: savedOrder) }
        if (committed != null) pendingOrder = committed
        cancel()
        return committed
    }

    fun cancel() {
        dragged = null
        dragOrder = null
    }

    private fun List<HomeSection>.moving(section: HomeSection, neighbor: HomeSection): List<HomeSection> =
        toMutableList().apply {
            val destination = indexOf(neighbor)
            remove(section)
            add(destination, section)
        }
}

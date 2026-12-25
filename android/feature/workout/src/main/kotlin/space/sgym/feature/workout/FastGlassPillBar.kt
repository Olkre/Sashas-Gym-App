package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Clear
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.model.Exercise

/**
 * The bottom controls (iOS toolbar and `GlassPillTrack`): filter pills over a row with the
 * filter-mode button, the search field and Create exercise. Tapping "All" again lists every pill.
 */
@Composable
internal fun SessionBottomBar(
    scopes: List<FilterScope>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onToggleMode: () -> Unit,
    modeLabel: String,
    query: String,
    onQueryChange: (String) -> Unit,
    onSearchFocusChange: (Boolean) -> Unit,
    onCreateExercise: () -> Unit,
    createMatchName: String?,
    onCreateMatch: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val background = MaterialTheme.colorScheme.surfaceContainer
    val accent = MaterialTheme.colorScheme.primary
    val pillState = remember { LazyListState() }
    var menu by remember { mutableStateOf(false) }
    val haptics = LocalHapticFeedback.current
    LaunchedEffect(selectedIndex) { if (selectedIndex >= 0) pillState.animateScrollToItem((selectedIndex - 1).coerceAtLeast(0)) }

    Column(
        modifier
            .fillMaxWidth()
            .drawBehind {
                val fadeHeight = 28.dp.toPx()
                drawRect(
                    Brush.verticalGradient(listOf(Color.Transparent, background), endY = fadeHeight),
                    size = Size(size.width, fadeHeight),
                )
                drawRect(background, topLeft = Offset(0f, fadeHeight))
            }
            .navigationBarsPadding()
            .padding(top = 28.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (createMatchName != null) {
            Surface(
                onClick = onCreateMatch,
                shape = CircleShape,
                color = accent,
                modifier = Modifier
                    .padding(horizontal = 20.dp)
                    .fillMaxWidth()
                    .height(54.dp),
            ) {
                Row(horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(horizontal = 16.dp)) {
                    Icon(FastIcons.Plus, contentDescription = null, tint = Color.White)
                    Spacer(Modifier.width(8.dp))
                    Text("Create “$createMatchName”", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        Box {
            LazyRow(
                state = pillState,
                contentPadding = PaddingValues(horizontal = PAGE_GUTTER),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.semantics { contentDescription = "Exercise filters" },
            ) {
                items(scopes.size, key = { scopes[it].id }) { index ->
                    val selected = index == selectedIndex
                    Text(
                        scopes[index].title,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (selected) Color.White else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(if (selected) accent else Color.Transparent)
                            .clickable {
                                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                if (selected && index == 0 && scopes.size > 1) menu = true else onSelect(index)
                            }
                            .semantics { this.selected = selected }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                Text("Choose a category", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
                scopes.drop(1).forEachIndexed { offset, scope ->
                    DropdownMenuItem(text = { Text(scope.title) }, onClick = { menu = false; onSelect(offset + 1) })
                }
            }
        }
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = PAGE_GUTTER),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            GlassCircle(onClick = onToggleMode, label = modeLabel) {
                Icon(FastIcons.Menu, contentDescription = null)
            }
            SearchField(query, onQueryChange, onSearchFocusChange, Modifier.weight(1f))
            GlassCircle(onClick = onCreateExercise, label = "Create exercise") {
                Icon(painter = androidx.compose.ui.res.painterResource(space.sgym.core.designsystem.R.drawable.ic_session_add_exercise), contentDescription = null, modifier = Modifier.size(24.dp))
            }
        }
    }
}

@Composable
private fun GlassCircle(onClick: () -> Unit, label: String, content: @Composable () -> Unit) {
    Surface(
        onClick = onClick,
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 4.dp,
        border = BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f)),
        modifier = Modifier
            .size(56.dp)
            .semantics { contentDescription = label },
    ) {
        Box(contentAlignment = Alignment.Center) { content() }
    }
}

@Composable
private fun SearchField(query: String, onQueryChange: (String) -> Unit, onFocusChange: (Boolean) -> Unit, modifier: Modifier) {
    val focus = LocalFocusManager.current
    val requester = remember { FocusRequester() }
    Surface(
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 4.dp,
        border = BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f)),
        modifier = modifier
            .height(56.dp)
            .clickable { requester.requestFocus() },
    ) {
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(FastIcons.Search, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.width(10.dp))
            Box(Modifier.weight(1f)) {
                if (query.isEmpty()) {
                    Text("Name or muscle", fontSize = 17.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = TextStyle(fontFamily = space.sgym.core.designsystem.InternFontFamily, fontSize = 17.sp, color = MaterialTheme.colorScheme.onSurface),
                    cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .focusRequester(requester)
                        .onFocusChanged { onFocusChange(it.isFocused) }
                        .semantics { contentDescription = "Search exercises" },
                )
            }
            if (query.isNotEmpty()) {
                IconButton(onClick = { onQueryChange(""); requester.requestFocus() }, modifier = Modifier.size(32.dp)) {
                    Icon(FastIcons.XmarkCircleFill, contentDescription = "Clear search", modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

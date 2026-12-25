package space.sgym.core.designsystem

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * iOS inset-grouped table styling (`UITableView.Style.insetGrouped`, as on Fast Gym's Profile):
 * rounded cards on a grouped page background, rows with an accent-tinted glyph, a title and an
 * optional grey subtitle, hairlines inset to the text, grey section headers and footers.
 */
object Grouped {
    val page: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF0E0F10) else Color(0xFFF2F2F7)
    val card: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF1C1C1E) else Color.White
    val pressed: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF2C2C2E) else Color(0xFFD1D1D6)
    val separator: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF38383B) else Color(0xFFC6C6C8)
    val secondary: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF98989F) else Color(0xFF8A8A8E)
    val tertiary: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF5A5A5E) else Color(0xFFC4C4C7)
    val fill: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF27282B) else Color(0xFFE3E3E8)
    val label: Color @Composable get() = if (isSystemInDarkTheme()) Color.White else Color.Black
    val destructive: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFFFF453A) else Color(0xFFFF3B30)

    val cardShape = RoundedCornerShape(26.dp)
    val sideMargin = 20.dp
    val rowPadding = 16.dp

    /** Where the hairline starts in a row with a glyph: the text's leading edge. */
    val iconInset = 54.dp
}

class GroupedSectionScope internal constructor() {
    internal val rows = mutableListOf<Pair<Dp, @Composable () -> Unit>>()

    /** Any row; [separatorInset] is where the hairline above the next row starts. */
    fun custom(separatorInset: Dp = Grouped.rowPadding, content: @Composable () -> Unit) {
        rows += separatorInset to content
    }

    /**
     * A standard cell: glyph, title, grey subtitle, then a grey value, a chevron or a trailing
     * control. A row with [onClick] highlights grey while pressed, like a table cell.
     */
    fun item(
        title: String,
        icon: ImageVector? = null,
        subtitle: String? = null,
        value: String? = null,
        chevron: Boolean = false,
        titleColor: Color? = null,
        iconTint: Color? = null,
        tag: String? = null,
        enabled: Boolean = true,
        onClick: (() -> Unit)? = null,
        trailing: (@Composable () -> Unit)? = null,
    ) = custom(if (icon != null) Grouped.iconInset else Grouped.rowPadding) {
        GroupedRow(title, icon, subtitle, value, chevron, titleColor, iconTint, tag, enabled, onClick, trailing)
    }
}

/** One card with an optional grey header above and footer below. */
@Composable
fun GroupedSection(
    header: String? = null,
    footer: String? = null,
    modifier: Modifier = Modifier,
    build: GroupedSectionScope.() -> Unit,
) {
    val rows = GroupedSectionScope().apply(build).rows
    if (rows.isEmpty()) return
    Column(modifier.fillMaxWidth().padding(horizontal = Grouped.sideMargin)) {
        if (header != null) {
            Text(
                header.uppercase(),
                fontSize = 13.sp,
                lineHeight = 18.sp,
                color = Grouped.secondary,
                modifier = Modifier.padding(start = Grouped.rowPadding, bottom = 7.dp).semantics { heading() },
            )
        }
        Column(Modifier.fillMaxWidth().clip(Grouped.cardShape).background(Grouped.card)) {
            rows.forEachIndexed { index, (_, row) ->
                if (index > 0) {
                    Box(
                        Modifier
                            .padding(start = rows[index - 1].first.coerceAtLeast(rows[index].first), end = Grouped.rowPadding)
                            .fillMaxWidth()
                            .height(0.5.dp)
                            .background(Grouped.separator),
                    )
                }
                row()
            }
        }
        if (footer != null) {
            Text(
                footer,
                fontSize = 13.sp,
                lineHeight = 18.sp,
                color = Grouped.secondary,
                modifier = Modifier.padding(start = Grouped.rowPadding, end = Grouped.rowPadding, top = 7.dp),
            )
        }
        Spacer(Modifier.height(if (footer != null) 28.dp else 22.dp))
    }
}

@Composable
private fun GroupedRow(
    title: String,
    icon: ImageVector?,
    subtitle: String?,
    value: String?,
    chevron: Boolean,
    titleColor: Color?,
    iconTint: Color?,
    tag: String?,
    enabled: Boolean,
    onClick: (() -> Unit)?,
    trailing: (@Composable () -> Unit)?,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val highlight by animateColorAsState(
        if (pressed) Grouped.pressed else Color.Transparent,
        // iOS cells highlight at once and fade out when the finger lifts.
        if (pressed) tween(0) else tween(350),
        label = "cellHighlight",
    )
    Row(
        Modifier
            .fillMaxWidth()
            .background(highlight)
            .then(
                if (onClick != null) {
                    Modifier.clickable(interactionSource = interaction, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
                } else Modifier,
            )
            .then(if (tag != null) Modifier.testTag(tag) else Modifier)
            .heightIn(min = 52.dp)
            .padding(horizontal = Grouped.rowPadding, vertical = if (subtitle != null) 10.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Box(Modifier.width(28.dp), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = iconTint ?: MaterialTheme.colorScheme.primary, modifier = Modifier.size(25.dp))
            }
            Spacer(Modifier.width(Grouped.iconInset - Grouped.rowPadding - 28.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                title,
                fontSize = 17.sp,
                lineHeight = 22.sp,
                color = (titleColor ?: Grouped.label).copy(alpha = if (enabled) 1f else 0.4f),
            )
            if (subtitle != null) {
                Text(subtitle, fontSize = 15.sp, lineHeight = 20.sp, color = Grouped.secondary)
            }
        }
        if (value != null) {
            Text(value, fontSize = 17.sp, color = Grouped.secondary, maxLines = 1, modifier = Modifier.padding(start = 8.dp))
        }
        if (trailing != null) {
            Box(Modifier.padding(start = 10.dp)) { trailing() }
        }
        if (chevron) {
            Icon(
                FastIcons.ChevronRight,
                contentDescription = null,
                tint = Grouped.tertiary,
                modifier = Modifier.padding(start = 8.dp).size(15.dp),
            )
        }
    }
}

/**
 * The iOS 26 switch: a wide capsule, green when on, with a pill thumb that springs across.
 * A light haptic marks each change, as UISwitch does.
 */
@Composable
fun GroupedSwitch(checked: Boolean, onCheckedChange: (Boolean) -> Unit, enabled: Boolean = true, modifier: Modifier = Modifier) {
    val dark = isSystemInDarkTheme()
    val haptics = LocalHapticFeedback.current
    val on = if (dark) Color(0xFF30D158) else Color(0xFF34C759)
    val off = if (dark) Color(0xFF39393D) else Color(0xFFE9E9EA)
    val track by animateColorAsState(if (checked) on else off, tween(200), label = "switchTrack")
    val thumbX by animateDpAsState(if (checked) 22.dp else 2.dp, spring(dampingRatio = 0.7f, stiffness = 700f), label = "switchThumb")
    Box(
        modifier
            .size(width = 61.dp, height = 28.dp)
            .clip(CircleShape)
            .background(track.copy(alpha = if (enabled) 1f else 0.5f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                enabled = enabled,
                role = Role.Switch,
            ) {
                haptics.performHapticFeedback(HapticFeedbackType.ToggleOn)
                onCheckedChange(!checked)
            }
            .semantics { this.stateDescription = if (checked) "On" else "Off" },
    ) {
        Box(
            Modifier
                .offset(x = thumbX, y = 2.dp)
                .size(width = 37.dp, height = 24.dp)
                .shadow(2.dp, CircleShape)
                .background(Color.White, CircleShape),
        )
    }
}

/** The iOS segmented control: a grey capsule track with the chosen segment raised in a pill. */
@Composable
fun <T> GroupedSegmented(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    enabled: Boolean = true,
    segmentWidth: Dp = 64.dp,
) {
    val dark = isSystemInDarkTheme()
    val haptics = LocalHapticFeedback.current
    val index = options.indexOfFirst { it.first == selected }.coerceAtLeast(0)
    val pillX by animateDpAsState(segmentWidth * index, spring(dampingRatio = 0.8f, stiffness = 600f), label = "segmentPill")
    Box(
        Modifier
            .height(34.dp)
            .width(segmentWidth * options.size + 4.dp)
            .clip(CircleShape)
            .background(Grouped.fill)
            .padding(2.dp),
    ) {
        Box(
            Modifier
                .offset(x = pillX)
                .size(width = segmentWidth, height = 30.dp)
                .shadow(if (dark) 0.dp else 1.dp, CircleShape)
                .background(if (dark) Color(0xFF636366) else Color.White, CircleShape),
        )
        Row {
            options.forEach { (value, label) ->
                Box(
                    Modifier
                        .size(width = segmentWidth, height = 30.dp)
                        .clip(CircleShape)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            enabled = enabled,
                            role = Role.RadioButton,
                        ) {
                            if (value != selected) {
                                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                onSelect(value)
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        label,
                        fontSize = 14.sp,
                        fontWeight = if (value == selected) FontWeight.SemiBold else FontWeight.Medium,
                        color = Grouped.label.copy(alpha = if (enabled) 1f else 0.4f),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

/** A large page title, like a navigation bar's large title before it collapses. */
@Composable
fun GroupedLargeTitle(title: String, modifier: Modifier = Modifier) {
    Text(
        title,
        fontSize = 34.sp,
        lineHeight = 41.sp,
        fontWeight = FontWeight.Bold,
        color = Grouped.label,
        modifier = modifier.padding(start = Grouped.sideMargin, end = Grouped.sideMargin, top = 12.dp, bottom = 10.dp).semantics { heading() },
    )
}

/** The stacked search field under a large title. */
@Composable
fun GroupedSearchField(query: String, onQueryChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier) {
    Row(
        modifier
            .padding(horizontal = 16.dp)
            .fillMaxWidth()
            .height(44.dp)
            .clip(CircleShape)
            .background(Grouped.fill)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(FastIcons.Search, contentDescription = null, tint = Grouped.secondary, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Box(Modifier.weight(1f)) {
            if (query.isEmpty()) Text(placeholder, fontSize = 17.sp, color = Grouped.secondary, maxLines = 1)
            BasicTextField(
                value = query,
                onValueChange = onQueryChange,
                singleLine = true,
                textStyle = TextStyle(fontSize = 17.sp, color = Grouped.label),
                cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                modifier = Modifier.fillMaxWidth().testTag("settings_search"),
            )
        }
        if (query.isNotEmpty()) {
            Icon(
                FastIcons.XmarkCircleFill,
                contentDescription = "Clear search",
                tint = Grouped.secondary,
                modifier = Modifier.size(20.dp).clip(CircleShape).clickable { onQueryChange("") },
            )
        }
    }
}

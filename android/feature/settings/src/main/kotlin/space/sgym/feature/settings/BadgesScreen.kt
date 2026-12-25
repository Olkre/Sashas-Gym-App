package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.BadgeList
import space.sgym.core.model.BarbellPlates
import space.sgym.core.model.BadgeStatus

/** iOS `BadgesViewController`: achievements from workouts, streaks, volume and variety, by category. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BadgesScreen(
    onBack: () -> Unit,
    viewModel: BadgesViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Badges") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
                actions = {
                    IconButton(onClick = viewModel::load, enabled = !state.loading) {
                        Icon(FastIcons.ArrowClockwise, contentDescription = "Refresh")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
    ) { padding ->
        val list = state.list
        when {
            list == null && state.loading -> LoadingState(padding = padding)
            list == null -> Column(Modifier.padding(padding).padding(24.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(FastIcons.Warning, contentDescription = null, tint = MaterialTheme.colorScheme.error)
                    Spacer(Modifier.width(10.dp))
                    Text("Couldn’t load badges", fontWeight = FontWeight.SemiBold)
                }
                state.error?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
            else -> BadgeList(list, PaddingValues(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp))
        }
    }
}

@Composable
private fun BadgeList(list: BadgeList, padding: PaddingValues) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item(key = "count") {
            Text(
                "${list.earnedCount} of ${list.totalCount} badges earned",
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
        }
        BadgeList.categories.forEach { (key, title) ->
            val rows = list.badges.filter { it.category == key }
            if (rows.isEmpty()) return@forEach
            item(key = "header-$key") {
                Text(
                    title,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 6.dp),
                )
            }
            itemsIndexed(rows, key = { _, badge -> badge.id }) { _, badge -> BadgeRow(badge) }
        }
    }
}

@Composable
private fun BadgeRow(badge: BadgeStatus) {
    val accent = MaterialTheme.colorScheme.primary
    val setting = StrengthBadgeSetting.of(badge.lift)?.takeIf { badge.target > BarbellPlates.BAR_LB }
    val plates = strengthBadgePlateSummary(badge.lift, badge.target)?.let { ", $it" }.orEmpty()
    val tileColor = if (badge.earned) accent.copy(alpha = 0.14f) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f)
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 10.dp)
            .semantics(mergeDescendants = true) {
                contentDescription = "${badge.name}$plates, ${if (badge.earned) "earned" else "locked, ${badge.progressLabel}"}. ${badge.description}"
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (setting != null) {
            // Plate milestones draw their bar, plates and setting instead of an icon.
            StrengthBadgeScene(
                setting = setting,
                targetLb = badge.target,
                reachedLb = badge.current,
                earned = badge.earned,
                modifier = Modifier
                    .size(width = 84.dp, height = 44.dp)
                    .background(tileColor, RoundedCornerShape(12.dp))
                    .padding(horizontal = 3.dp, vertical = 2.dp),
            )
        } else Box(
            Modifier
                .size(44.dp)
                .background(tileColor, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (badge.earned) Icon(painterResource(DesignR.drawable.ic_trophy), contentDescription = null, tint = accent, modifier = Modifier.size(22.dp))
            else Icon(FastIcons.Lock, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(badge.name, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text(badge.description, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 14.sp)
            if (!badge.earned) {
                Spacer(Modifier.height(4.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    LinearProgressIndicator(
                        progress = { badge.fraction },
                        color = accent,
                        trackColor = accent.copy(alpha = 0.14f),
                        strokeCap = StrokeCap.Round,
                        modifier = Modifier.weight(1f).height(4.dp),
                    )
                    Spacer(Modifier.width(10.dp))
                    Text(badge.progressLabel, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 12.sp)
                }
            }
        }
        if (badge.earned) {
            Spacer(Modifier.width(8.dp))
            Icon(FastIcons.Checkmark, contentDescription = null, tint = accent)
        }
    }
}

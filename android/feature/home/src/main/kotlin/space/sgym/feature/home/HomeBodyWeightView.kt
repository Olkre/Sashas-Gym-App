package space.sgym.feature.home

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.BodyWeight
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.BodyWeightTrend
import space.sgym.core.model.WeightUnit

data class HomeBodyWeightState(
    val loading: Boolean = true,
    val failed: Boolean = false,
    /** Up to 30 recent measurements, oldest first, to compute 7-day dots & streak. */
    val entries: List<BodyWeightEntry> = emptyList(),
    val unit: WeightUnit = WeightUnit.LB,
)

@HiltViewModel
class HomeBodyWeightViewModel @Inject constructor(
    home: HomeRepository,
    settings: SettingsRepository,
) : ViewModel() {
    val state: StateFlow<HomeBodyWeightState> = combine(home.observeBodyWeight(limit = 30), settings.weightUnit) { result, unit ->
        HomeBodyWeightState(
            loading = false,
            failed = result.isFailure,
            entries = result.getOrDefault(emptyList()),
            unit = unit,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), HomeBodyWeightState())
}

/** iOS `HomeBodyWeightView`: latest weight, 7-day dot streak, and quick log shortcut. */
@Composable
internal fun BodyWeightCard(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    viewModel: HomeBodyWeightViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    val trend = remember(state.entries) { BodyWeightTrend(state.entries, Instant.now()) }
    val latest = state.entries.lastOrNull()
    val value = latest?.let { BodyWeight.display(it.weightLb, state.unit) } ?: "—"
    val detail = when {
        state.loading -> "Loading…"
        latest == null && state.failed -> "Open tracker to try again"
        latest == null -> "Log your first measurement"
        else -> {
            val date = dates.format(latest.recordedAt)
            BodyWeight.changeSinceLastLb(state.entries)
                ?.let { "$date  ·  ${BodyWeight.signed(it, state.unit)} since last entry" }
                ?: date
        }
    }
    Card(
        onClick = onClick,
        modifier = modifier
            .fillMaxWidth()
            .testTag("home_body_weight")
            .semantics(mergeDescendants = true) { contentDescription = "Body weight, $value, $detail" },
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = DashboardSurface),
    ) {
        Column(Modifier.padding(horizontal = 18.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(
                    Modifier.size(38.dp).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        painterResource(DesignR.drawable.ic_scale),
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Text("Body weight", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                if (!trend.loggedToday) {
                    FilledTonalButton(
                        onClick = onClick,
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 0.dp),
                    ) {
                        Icon(FastIcons.Plus, contentDescription = null, modifier = Modifier.size(16.dp))
                        Text("Log today", style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(start = 4.dp))
                    }
                }
                Icon(
                    FastIcons.ChevronRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Text(value, fontSize = 24.sp, fontWeight = FontWeight.Bold)
            Text(
                detail,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (state.entries.isNotEmpty()) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    trend.lastWeek.forEach { done ->
                        Box(
                            Modifier
                                .size(9.dp)
                                .background(
                                    if (done) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                                    CircleShape,
                                ),
                        )
                    }
                    Text(
                        if (trend.streak >= 2) "${trend.streak}-day streak" else "Last 7 days",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 4.dp),
                    )
                }
            }
        }
    }
}

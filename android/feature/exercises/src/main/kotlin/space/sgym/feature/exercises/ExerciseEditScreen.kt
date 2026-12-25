package space.sgym.feature.exercises

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Slider
import androidx.compose.material3.Card
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuAnchorType
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.ExerciseIcons
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MuscleUsageItem

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ExerciseEditScreen(
    exerciseId: String?,
    onDone: () -> Unit,
    onSavedId: (String) -> Unit = {},
    initialName: String? = null,
    viewModel: ExerciseEditViewModel =
        hiltViewModel<ExerciseEditViewModel, ExerciseEditViewModel.Factory>(key = "edit-$exerciseId") { it.create(exerciseId) },
) {
    LaunchedEffect(initialName) {
        if (viewModel.isNew && !initialName.isNullOrBlank() && viewModel.form.name.isEmpty()) {
            viewModel.updateName(initialName)
        }
    }
    LaunchedEffect(viewModel.saved) {
        if (viewModel.saved) {
            viewModel.savedExerciseId?.let(onSavedId)
            onDone()
        }
    }
    val form = viewModel.form
    var showIconPicker by remember { mutableStateOf(false) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (viewModel.isNew) "New exercise" else "Edit exercise") },
                navigationIcon = { IconButton(onClick = onDone) { Icon(FastIcons.Xmark, contentDescription = "Cancel") } },
                actions = {
                    TextButton(onClick = viewModel::save, enabled = form.name.isNotBlank() && !viewModel.isSaving && !viewModel.isLoading && !viewModel.estimating && !viewModel.describing && !(viewModel.isNew && viewModel.generatingIcon)) { Text("Save") }
                },
            )
        },
    ) { padding ->
        if (viewModel.isLoading) {
            Box(Modifier.padding(padding).padding(24.dp)) { CircularProgressIndicator() }
            return@Scaffold
        }
        LazyColumn(
            Modifier.fillMaxSize().imePadding(),
            contentPadding = padding,
        ) {
            item {
                Card(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    onClick = { showIconPicker = true },
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        ExerciseBadge(
                            name = form.name.ifBlank { "Exercise" },
                            icon = form.icon,
                            type = form.type.wire,
                            size = 56.dp,
                        )
                        Column(Modifier.weight(1f)) {
                            Text(
                                text = "Exercise Icon",
                                style = MaterialTheme.typography.titleMedium,
                            )
                            val iconLabel = remember(form.icon) {
                                val current = form.icon
                                val key = current?.removePrefix("ExerciseIcons/")
                                ExerciseIcons.allBundledIcons.firstOrNull { it.key == key }?.label
                                    ?: if (current == null) "Automatic (from name & type)" else current
                            }
                            Text(
                                text = iconLabel,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        TextButton(onClick = { showIconPicker = true }) {
                            Text("Change")
                        }
                    }
                }
            }
            item {
                OutlinedTextField(
                    value = form.name,
                    onValueChange = viewModel::updateName,
                    label = { Text("Name") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
            item {
                TextButton(onClick = viewModel::generateIcon, enabled = form.name.isNotBlank() && !viewModel.generatingIcon && !viewModel.isSaving) {
                    Text(if (viewModel.generatingIcon) "Generating icon…" else "Generate an icon with AI")
                }
                viewModel.notice?.let { Text(it, modifier = Modifier.padding(horizontal = 16.dp)) }
            }
            item { TypePicker(form.type, viewModel::updateType) }
            item {
                OutlinedTextField(
                    value = form.description,
                    onValueChange = viewModel::updateDescription,
                    label = { Text("Description (optional)") },
                    minLines = 2,
                    modifier = Modifier.fillMaxWidth().padding(16.dp),
                )
            }
            item {
                TextButton(onClick = viewModel::generateDescription, enabled = form.name.isNotBlank() && !viewModel.describing && !viewModel.isSaving) {
                    Text(if (viewModel.describing) "Writing description…" else "Generate description")
                }
                TextButton(onClick = viewModel::estimateMuscles, enabled = form.name.isNotBlank() && viewModel.categories.isNotEmpty() && !viewModel.estimating && !viewModel.isSaving) {
                    Text(if (viewModel.estimating) "Estimating muscles…" else "Estimate muscle activation")
                }
            }
            if (form.activations.isNotEmpty() && viewModel.categories.isNotEmpty()) {
                item {
                    val allMuscles = remember(viewModel.categories) {
                        viewModel.categories.flatMap { it.muscles }.associateBy { it.id }
                    }
                    val previewItems = form.activations.mapNotNull { (muscleId, pct) ->
                        val muscle = allMuscles[muscleId] ?: return@mapNotNull null
                        val weight = (pct / 10.0).coerceAtLeast(0.5)
                        MuscleUsageItem(name = muscle.name, sets = weight.toInt().coerceAtLeast(1), activationWeightedSets = weight)
                    }
                    if (previewItems.isNotEmpty()) {
                        BodyMapCard(
                            rawItems = previewItems,
                            periodLabel = "Target muscles",
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                        )
                    }
                }
            }
            viewModel.error?.let { message ->
                item { Text(message, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 16.dp)) }
            }
            viewModel.categories.forEach { category ->
                item(key = category.id) {
                    Text(category.name, style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(start = 16.dp, top = 12.dp))
                    FlowRow(
                        Modifier.padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        category.muscles.forEach { muscle ->
                            FilterChip(
                                selected = muscle.id in form.muscleIds,
                                onClick = { viewModel.toggleMuscle(muscle.id) },
                                label = { Text(muscle.name) },
                            )
                        }
                    }
                    category.muscles.filter { it.id in form.muscleIds }.forEach { muscle ->
                        val percent = form.activations[muscle.id] ?: 0
                        Column(Modifier.padding(horizontal = 16.dp)) {
                            Text("${muscle.name}: $percent%", style = MaterialTheme.typography.bodyMedium)
                            Slider(value = percent.toFloat(), onValueChange = { viewModel.setActivation(muscle.id, it.toInt()) },
                                valueRange = 0f..100f, steps = 99, enabled = !viewModel.isSaving)
                        }
                    }
                }
            }
        }
    }

    if (showIconPicker) {
        ExerciseIconPickerDialog(
            selectedIcon = form.icon,
            onDismiss = { showIconPicker = false },
            onSelect = { picked ->
                viewModel.selectIcon(picked)
                showIconPicker = false
            },
        )
    }
}

@Composable
private fun ExerciseIconPickerDialog(
    selectedIcon: String?,
    onDismiss: () -> Unit,
    onSelect: (String?) -> Unit,
) {
    val cleanSelectedKey = selectedIcon?.removePrefix("ExerciseIcons/")
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Choose exercise icon") },
        text = {
            Column(Modifier.fillMaxWidth()) {
                FilterChip(
                    selected = selectedIcon == null,
                    onClick = { onSelect(null) },
                    label = { Text("Automatic (match name & type)") },
                    modifier = Modifier.padding(bottom = 12.dp),
                )
                if (selectedIcon?.startsWith("generated:") == true) {
                    FilterChip(selected = true, onClick = { onSelect(selectedIcon) }, label = { Text("Generated icon") })
                }
                LazyVerticalGrid(
                    columns = GridCells.Fixed(5),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.height(300.dp),
                ) {
                    items(ExerciseIcons.allBundledIcons, key = { it.key }) { item ->
                        val isSelected = cleanSelectedKey == item.key
                        Surface(
                            onClick = { onSelect("ExerciseIcons/${item.key}") },
                            shape = RoundedCornerShape(12.dp),
                            color = if (isSelected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f),
                            border = if (isSelected) BorderStroke(2.dp, MaterialTheme.colorScheme.primary) else null,
                            modifier = Modifier
                                .size(48.dp)
                                .aspectRatio(1f),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(
                                    painter = painterResource(item.res),
                                    contentDescription = item.label,
                                    tint = if (isSelected) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(26.dp),
                                )
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Close") }
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TypePicker(selected: ExerciseType, onSelect: (ExerciseType) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(expanded = expanded, onExpandedChange = { expanded = it }, modifier = Modifier.padding(horizontal = 16.dp)) {
        OutlinedTextField(
            value = selected.label,
            onValueChange = {},
            readOnly = true,
            label = { Text("Type") },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded) },
            modifier = Modifier.fillMaxWidth().menuAnchor(ExposedDropdownMenuAnchorType.PrimaryNotEditable),
        )
        ExposedDropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            ExerciseType.entries.forEach { type ->
                DropdownMenuItem(text = { Text(type.label) }, onClick = { onSelect(type); expanded = false })
            }
        }
    }
}

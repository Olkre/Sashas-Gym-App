package space.sgym.feature.exercises

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import space.sgym.core.data.ExerciseGenerationRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.designsystem.ExerciseIcons
import space.sgym.core.model.ExerciseInput
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MuscleCategory

data class ExerciseForm(
    val name: String = "",
    val type: ExerciseType = ExerciseType.BARBELL,
    val description: String = "",
    val activations: Map<String, Int> = emptyMap(),
    val icon: String? = null,
) {
    val muscleIds: Set<String> get() = activations.keys
}

@HiltViewModel(assistedFactory = ExerciseEditViewModel.Factory::class)
class ExerciseEditViewModel @AssistedInject constructor(
    @Assisted private val exerciseId: String?,
    private val repository: ExerciseRepository,
    private val generation: ExerciseGenerationRepository,
) : ViewModel() {
    val isNew = exerciseId == null
    private var storedForm by mutableStateOf(ExerciseForm())
    private var revision = 0
    var form: ExerciseForm
        get() = storedForm
        set(value) { revision++; storedForm = value }
    var categories by mutableStateOf<List<MuscleCategory>>(emptyList())
        private set
    var isLoading by mutableStateOf(exerciseId != null)
        private set
    var isSaving by mutableStateOf(false)
        private set
    var estimating by mutableStateOf(false)
        private set
    var describing by mutableStateOf(false)
        private set
    var generatingIcon by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var saved by mutableStateOf(false)
        private set
    var savedExerciseId by mutableStateOf<String?>(exerciseId)
        private set
    var notice by mutableStateOf<String?>(null)
        private set
    private var iconRevision = 0
    private var iconDirty = false
    private var typeEditedManually = false
    private var descriptionEditedManually = false
    private var musclesEditedManually = false
    private var autoSuggestJob: Job? = null
    private var loadedName: String? = null
    private var loadedType: ExerciseType? = null
    private var iconWatch: Job? = null

    init {
        viewModelScope.launch {
            repository.muscleCategories().onSuccess { categories = it }.onFailure { error = "Couldn't load muscles. Reopen this editor to retry." }
        }
        if (exerciseId != null) viewModelScope.launch {
            val exercise = try {
                withTimeout(15_000) { repository.observeExercise(exerciseId).filterNotNull().first() }
            } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
                isLoading = false; error = "Couldn't load this exercise. Close the editor and retry."
                return@launch
            }
            loadedName = exercise.name
            loadedType = exercise.type
            form = ExerciseForm(exercise.name, exercise.type, exercise.description.orEmpty(),
                exercise.muscles.associate { it.muscleGroupId to it.percent.toInt().coerceIn(0, 100) }, exercise.icon)
            isLoading = false
            generation.iconJobs().first().getOrNull()?.lastOrNull { it.exerciseId == exerciseId && it.running }?.let {
                watchIcon(it.id, form.name, form.type)
            }
        }
    }

    fun updateName(name: String) {
        form = form.copy(name = name)
        if (isNew) scheduleAutoSuggestions(name)
    }

    fun updateType(type: ExerciseType) {
        typeEditedManually = true
        form = form.copy(type = type)
    }

    fun updateDescription(description: String) {
        descriptionEditedManually = description.isNotBlank()
        form = form.copy(description = description)
    }

    private fun scheduleAutoSuggestions(name: String) {
        autoSuggestJob?.cancel()
        val trimmed = name.trim()
        if (trimmed.length < 3) return
        autoSuggestJob = viewModelScope.launch {
            delay(650L)
            if (form.name.trim() != trimmed || categories.isEmpty()) return@launch
            val icons = ExerciseIcons.allBundledIcons.map { "ExerciseIcons/${it.key}" to it.label }
            runCatching {
                generation.suggestDraftMetadata(trimmed, categories.flatMap { it.muscles }, icons)
            }.onSuccess { suggestion ->
                if (form.name.trim() != trimmed) return@onSuccess
                var updated = form
                if (!typeEditedManually) updated = updated.copy(type = suggestion.type)
                if (!iconDirty && suggestion.icon != null) updated = updated.copy(icon = suggestion.icon)
                if (!musclesEditedManually && suggestion.activations.isNotEmpty()) {
                    updated = updated.copy(activations = suggestion.activations)
                }
                form = updated
            }
            if (!descriptionEditedManually) {
                runCatching {
                    generation.description(trimmed, form.type)
                }.onSuccess { text ->
                    if (form.name.trim() == trimmed && !descriptionEditedManually && text.isNotBlank()) {
                        form = form.copy(description = text)
                    }
                }
            }
        }
    }

    fun toggleMuscle(id: String) {
        if (isSaving) return
        musclesEditedManually = true
        form = form.copy(activations = if (id in form.muscleIds) form.activations - id else form.activations + (id to 100))
    }

    fun setActivation(id: String, value: Int) {
        if (!isSaving) {
            musclesEditedManually = true
            form = form.copy(activations = form.activations + (id to value.coerceIn(0, 100)))
        }
    }

    fun selectIcon(icon: String?) {
        iconRevision++
        iconDirty = true
        form = form.copy(icon = icon)
    }

    fun estimateMuscles() {
        if (estimating || isSaving || form.name.isBlank() || categories.isEmpty()) return
        val requested = form
        val version = revision
        estimating = true; error = null
        viewModelScope.launch {
            try {
                val values = generation.estimate(requested.name, categories.flatMap { it.muscles })
                if (revision == version) {
                    musclesEditedManually = true
                    form = form.copy(activations = values)
                } else {
                    notice = "Exercise changed. Tap Estimate again to use the new values."
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Couldn't estimate muscles."
            } finally {
                estimating = false
            }
        }
    }

    fun generateDescription() {
        if (describing || isSaving || form.name.isBlank()) return
        val requested = form
        val version = revision
        describing = true; error = null
        viewModelScope.launch {
            try {
                val text = generation.description(requested.name, requested.type)
                if (revision == version) {
                    descriptionEditedManually = true
                    form = form.copy(description = text)
                } else {
                    notice = "Exercise changed. Tap Generate description again to use the new values."
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Couldn't generate description."
            } finally {
                describing = false
            }
        }
    }

    fun generateIcon() {
        if (generatingIcon || isSaving || form.name.isBlank()) return
        if (exerciseId != null && (form.name != loadedName || form.type != loadedType)) {
            error = "Save name and type changes before generating an icon."
            return
        }
        val requested = form
        val requestedIconRevision = iconRevision
        generatingIcon = true; error = null
        viewModelScope.launch {
            try {
                val id = generation.startIcon(exerciseId, requested.name, requested.type, requested.description)
                if (exerciseId == null && form.name == requested.name && form.type == requested.type && form.icon == requested.icon && iconRevision == requestedIconRevision) {
                    selectIcon("generated:$id")
                }
                watchIcon(id, requested.name, requested.type)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Couldn't generate icon."; generatingIcon = false
            }
        }
    }

    private fun watchIcon(id: String, name: String, type: ExerciseType) {
        iconWatch?.cancel()
        generatingIcon = true
        val expectedIcon = form.icon
        val expectedRevision = iconRevision
        iconWatch = viewModelScope.launch {
            try {
                val source = if (exerciseId == null) generation.draftIcon(id) else generation.iconJobs()
                    .map { result -> result.map { list -> list.firstOrNull { it.id == id } } }
                source.collect { result ->
                    val job = result.getOrThrow() ?: return@collect
                    generatingIcon = job.running
                    if (!job.running) {
                        if (job.status == "succeeded") {
                            if (form.name == name && form.type == type && form.icon == expectedIcon && iconRevision == expectedRevision) {
                                storedForm = form.copy(icon = job.icon)
                                if (exerciseId != null) iconDirty = false
                            }
                            notice = "Icon ready."
                        } else {
                            error = job.error ?: "Couldn't generate icon. Try again."
                        }
                        throw IconFinished()
                    }
                }
            } catch (_: IconFinished) {
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Couldn't follow icon generation. Reopen the editor to retry."
            } finally {
                generatingIcon = false
            }
        }
    }

    private class IconFinished : Exception()

    fun save() {
        if (form.name.isBlank() || isSaving || isLoading || estimating || describing || (isNew && generatingIcon)) return
        isSaving = true; error = null
        val input = ExerciseInput(
            form.name,
            form.type,
            form.description,
            form.muscleIds.toList(),
            form.icon,
            activationPercents = form.activations,
            preserveIcon = exerciseId != null && !iconDirty,
        )
        viewModelScope.launch {
            if (exerciseId == null) {
                repository.create(input)
                    .onSuccess { newId ->
                        savedExerciseId = newId
                        saved = true
                    }
                    .onFailure { error = it.message }
            } else {
                repository.update(exerciseId, input)
                    .onSuccess {
                        savedExerciseId = exerciseId
                        saved = true
                    }
                    .onFailure { error = it.message }
            }
            isSaving = false
        }
    }

    @AssistedFactory
    interface Factory {
        fun create(exerciseId: String?): ExerciseEditViewModel
    }
}

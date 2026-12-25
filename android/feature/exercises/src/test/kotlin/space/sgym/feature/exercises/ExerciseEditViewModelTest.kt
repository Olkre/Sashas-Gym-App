package space.sgym.feature.exercises

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.test.*
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.*
import space.sgym.core.model.*

@OptIn(ExperimentalCoroutinesApi::class)
class ExerciseEditViewModelTest {
    @Before fun setup() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun teardown() = Dispatchers.resetMain()
    private class Exercises : ExerciseRepository {
        val exercise = Exercise("x", "Press", ExerciseType.BARBELL, "Old description", "ExerciseIcons/barbell", emptyList(), listOf(MuscleActivation("m", "Triceps", 40.0)))
        var saved: ExerciseInput? = null
        override fun observeExercises() = flowOf(listOf(exercise))
        override fun observeExercise(id: String) = flowOf(exercise)
        override fun observeProgress(exerciseId: String, historyLimit: Int) = flowOf(Result.success<ExerciseProgress?>(null))
        override suspend fun lastSession(exerciseId: String) = emptyList<SetMetrics>()
        override suspend fun muscleCategories() = Result.success(listOf(MuscleCategory("c", "Arms", listOf(MuscleGroup("m", "Triceps")))))
        override suspend fun create(input: ExerciseInput): Result<String> { saved = input; return Result.success("new") }
        override suspend fun update(id: String, input: ExerciseInput): Result<Unit> { saved = input; return Result.success(Unit) }
    }
    private class Generation : ExerciseGenerationRepository {
        val description = CompletableDeferred<String>()
        val estimate = CompletableDeferred<Map<String, Int>>()
        override suspend fun description(name: String, type: ExerciseType) = description.await()
        override suspend fun estimate(name: String, muscles: List<MuscleGroup>) = estimate.await()
        override suspend fun startIcon(exerciseId: String?, name: String, type: ExerciseType, description: String) = "job"
        override fun draftIcon(jobId: String) = flowOf(Result.success<ExerciseIconJob?>(ExerciseIconJob(status = "succeeded", icon = "generated:job")))
        override fun iconJobs() = flowOf(Result.success(emptyList<ExerciseIconJob>()))
        override suspend fun acknowledge(jobId: String) = Unit
    }
    @Test fun existingActivationsRoundTripAndUnchangedIconIsPreserved() = runTest {
        val exercises = Exercises()
        val vm = ExerciseEditViewModel("x", exercises, Generation())
        assertEquals(40, vm.form.activations["m"])
        vm.save()
        assertEquals(mapOf("m" to 40), exercises.saved!!.activationPercents)
        assertTrue(exercises.saved!!.preserveIcon)
    }
    @Test fun sliderAndManualIconAreSavedWithoutReplacingOtherValues() = runTest {
        val exercises = Exercises()
        val vm = ExerciseEditViewModel("x", exercises, Generation())
        vm.setActivation("m", 0)
        vm.selectIcon("ExerciseIcons/dumbbell")
        vm.save()
        assertEquals(0, exercises.saved!!.activationPercents["m"])
        assertFalse(exercises.saved!!.preserveIcon)
        assertEquals("ExerciseIcons/dumbbell", exercises.saved!!.icon)
    }
    @Test fun generatedDescriptionDoesNotOverwriteNewerTyping() = runTest {
        val generation = Generation()
        val vm = ExerciseEditViewModel("x", Exercises(), generation)
        vm.generateDescription()
        vm.form = vm.form.copy(description = "My new description")
        generation.description.complete("AI description")
        assertEquals("My new description", vm.form.description)
        assertFalse(vm.describing)
    }
    @Test fun estimateDoesNotOverwriteNewerSliderChanges() = runTest {
        val generation = Generation()
        val vm = ExerciseEditViewModel("x", Exercises(), generation)
        vm.estimateMuscles()
        vm.setActivation("m", 55)
        generation.estimate.complete(mapOf("m" to 80))
        assertEquals(55, vm.form.activations["m"])
    }
    @Test fun draftIconIsAdoptedWhenCreatingExercise() = runTest {
        val exercises = Exercises()
        val vm = ExerciseEditViewModel(null, exercises, Generation())
        vm.form = vm.form.copy(name = "New press")
        vm.generateIcon()
        vm.save()
        assertEquals("generated:job", exercises.saved!!.icon)
    }
}

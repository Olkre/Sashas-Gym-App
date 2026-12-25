package space.sgym.core.data.di

import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.AnalyticsTracker
import space.sgym.core.data.AppVersionReporter
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.CoachRepository
import space.sgym.core.data.DefaultCoachRepository
import space.sgym.core.data.ConvexAppVersionReporter
import space.sgym.core.data.ConvexAuthRepository
import space.sgym.core.data.ConvexExerciseRepository
import space.sgym.core.data.ConvexHomeRepository
import space.sgym.core.data.ConvexWorkoutRepository
import space.sgym.core.data.DefaultActiveWorkoutRepository
import space.sgym.core.data.DefaultSettingsRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.PostHogAnalyticsTracker
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutRepository

@Module
@InstallIn(SingletonComponent::class)
internal interface DataModule {
    @Binds fun bindAnalyticsTracker(impl: PostHogAnalyticsTracker): AnalyticsTracker
    @Binds fun bindAppVersionReporter(impl: ConvexAppVersionReporter): AppVersionReporter
    @Binds fun bindExerciseGeneration(impl: space.sgym.core.data.ConvexExerciseGenerationRepository): space.sgym.core.data.ExerciseGenerationRepository
    @Binds fun bindWorkoutRepository(impl: ConvexWorkoutRepository): WorkoutRepository
    @Binds fun bindAuthRepository(impl: ConvexAuthRepository): AuthRepository
    @Binds fun bindExerciseRepository(impl: ConvexExerciseRepository): ExerciseRepository
    @Binds fun bindActiveWorkoutRepository(impl: DefaultActiveWorkoutRepository): ActiveWorkoutRepository
    @Binds fun bindHomeRepository(impl: ConvexHomeRepository): HomeRepository
    @Binds fun bindCoachRepository(impl: DefaultCoachRepository): CoachRepository
    @Binds fun bindSettingsRepository(impl: DefaultSettingsRepository): SettingsRepository
    @Binds fun bindBadgeRepository(impl: space.sgym.core.data.ConvexBadgeRepository): space.sgym.core.data.BadgeRepository
}

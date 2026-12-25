package space.sgym.core.database.di

import android.content.Context
import androidx.room.Room
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.convex.ConvexEnvironment
import space.sgym.core.database.ExerciseDao
import space.sgym.core.database.SGymDatabase
import space.sgym.core.database.WorkoutDraftDao

@Module
@InstallIn(SingletonComponent::class)
internal object DatabaseModule {
    private val MIGRATION_1_2 = object : Migration(1, 2) {
        override fun migrate(db: SupportSQLiteDatabase) {
            db.execSQL("ALTER TABLE exercises ADD COLUMN ukName TEXT")
            db.execSQL("ALTER TABLE exercises ADD COLUMN ukDescription TEXT")
        }
    }

    @Provides
    @Singleton
    fun provideDatabase(
        @ApplicationContext context: Context,
        config: ConvexConfig,
    ): SGymDatabase {
        val dbName = if (config.environment == ConvexEnvironment.TEST) "sgym_test.db" else "sgym.db"
        return Room.databaseBuilder(context, SGymDatabase::class.java, dbName)
            .addMigrations(MIGRATION_1_2)
            .fallbackToDestructiveMigration(dropAllTables = true)
            .build()
    }

    @Provides
    fun provideExerciseDao(db: SGymDatabase): ExerciseDao = db.exerciseDao()

    @Provides
    fun provideWorkoutDraftDao(db: SGymDatabase): WorkoutDraftDao = db.workoutDraftDao()
}

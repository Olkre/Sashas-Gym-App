import fs from 'node:fs'
import path from 'node:path'

const root = path.resolve(import.meta.dirname, '..')

const FEATURE_DOMAINS = [
  'auth',
  'home',
  'workout',
  'history',
  'exercises',
  'coach',
  'settings',
]

// 3-way file parity map: [domain, ios, android, web]
const PARITY_FILES = [
  // Auth
  ['auth', 'ios/FastGym/features/auth/AuthViewController.swift', 'android/feature/auth/src/main/kotlin/space/sgym/feature/auth/SignInScreen.kt', 'web/src/features/auth/AuthScreen.tsx'],

  // Home
  ['home', 'ios/FastGym/features/home/HomeViewController.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/HomeScreen.kt', 'web/src/features/home/HomeScreen.tsx'],
  ['home', 'ios/FastGym/HomeWeekCalendarView.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/HomeWeekCalendarView.kt', 'web/src/features/home/HomeWeekCalendarView.tsx'],
  ['home', 'ios/FastGym/HomeBodyWeightView.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/HomeBodyWeightView.kt', 'web/src/features/home/HomeBodyWeightView.tsx'],
  ['home', 'ios/FastGym/HomePlannedWorkoutsView.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/HomePlannedWorkoutsView.kt', 'web/src/features/home/HomePlannedWorkoutsView.tsx'],
  ['home', 'ios/FastGym/HomeHighlightsStripView.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/HomeSections.kt', 'web/src/features/home/HomeHighlightsStripView.tsx'],
  ['home', 'ios/FastGym/CommunityProfileViewController.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/CommunityProfileScreen.kt', 'web/src/features/home/CommunityProfileScreen.tsx'],
  ['home', 'ios/FastGym/CommunityPodiumView.swift', 'android/feature/home/src/main/kotlin/space/sgym/feature/home/LeaderboardScreen.kt', 'web/src/features/home/LeaderboardScreen.tsx'],

  // Workout
  ['workout', 'ios/FastGym/features/workout/SessionViewController.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/SessionScreen.kt', 'web/src/features/workout/SessionScreen.tsx'],
  ['workout', 'ios/FastGym/ExerciseLogViewController.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/ExerciseLogScreen.kt', 'web/src/features/workout/ExerciseLogSheet.tsx'],
  ['workout', 'ios/FastGym/SetRowView.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/SetRowView.kt', 'web/src/features/workout/SetRowView.tsx'],
  ['workout', 'ios/FastGym/SetValueScrubber.swift', 'android/core/model/src/main/kotlin/space/sgym/core/model/SetValueScrub.kt', 'web/src/features/workout/SetValueScrub.ts'],
  ['workout', 'ios/FastGym/SetValueScrubber.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/SetValueScrubber.kt', 'web/src/features/workout/SetValueScrubber.tsx'],
  ['workout', 'ios/FastGym/FitnessValueRulerView.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/FitnessValueRulerView.kt', 'web/src/components/ValueRuler.tsx'],
  ['workout', 'ios/FastGym/PartnerWorkoutViewController.swift', 'android/feature/workout/src/main/kotlin/space/sgym/feature/workout/PartnerWorkoutScreen.kt', 'web/src/features/workout/LinkedWorkout.tsx'],
  ['workout', 'ios/FastGym/SessionPhoto.swift', 'android/core/data/src/main/kotlin/space/sgym/core/data/WorkoutRepository.kt', 'web/src/features/workout/SessionPhoto.tsx'],

  // History & Plans
  ['history', 'ios/FastGym/features/history/WorkoutLibraryViewController.swift', 'android/feature/history/src/main/kotlin/space/sgym/feature/history/HistoryScreen.kt', 'web/src/features/history/HistoryScreen.tsx'],
  ['history', 'ios/FastGym/PastWorkoutViewController.swift', 'android/feature/history/src/main/kotlin/space/sgym/feature/history/PastWorkoutScreen.kt', 'web/src/features/history/PastWorkoutScreen.tsx'],
  ['history', 'ios/FastGym/SavedWorkoutEditorViewController.swift', 'android/feature/history/src/main/kotlin/space/sgym/feature/history/SavedWorkoutEditorScreen.kt', 'web/src/features/history/SavedWorkoutEditorScreen.tsx'],
  ['history', 'ios/FastGym/HomeSessionDeletion.swift', 'android/feature/history/src/main/kotlin/space/sgym/feature/history/SessionDeletionSnackbar.kt', 'web/src/features/history/SessionDeletionSnackbar.tsx'],

  // Exercises
  ['exercises', 'ios/FastGym/features/exercises/ExercisesViewController.swift', 'android/feature/exercises/src/main/kotlin/space/sgym/feature/exercises/ExerciseLibraryScreen.kt', 'web/src/features/exercises/ExerciseLibraryScreen.tsx'],
  ['exercises', 'ios/FastGym/HistoryChartView.swift', 'android/feature/exercises/src/main/kotlin/space/sgym/feature/exercises/ExerciseDetailScreen.kt', 'web/src/features/exercises/ExerciseDetailScreen.tsx'],
  ['exercises', 'ios/FastGym/CreateExerciseViewController.swift', 'android/feature/exercises/src/main/kotlin/space/sgym/feature/exercises/ExerciseEditScreen.kt', 'web/src/features/exercises/ExerciseEditScreen.tsx'],
  ['exercises', 'ios/FastGym/LiftPercentile.swift', 'android/feature/exercises/src/main/kotlin/space/sgym/feature/exercises/LiftPercentile.kt', 'web/src/features/exercises/LiftPercentile.tsx'],

  // Coach
  ['coach', 'ios/FastGym/features/coach/CoachViewController.swift', 'android/feature/coach/src/main/kotlin/space/sgym/feature/coach/CoachScreen.kt', 'web/src/features/coach/CoachHome.tsx'],
  ['coach', 'ios/FastGym/CoachContent.swift', 'android/feature/coach/src/main/kotlin/space/sgym/feature/coach/CoachContent.kt', 'web/src/features/coach/card-contract.ts'],

  // Settings & Profile
  ['settings', 'ios/FastGym/features/settings/ProfileViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/SettingsScreen.kt', 'web/src/features/settings/SettingsScreen.tsx'],
  ['settings', 'ios/FastGym/features/settings/ProfilePhotoCropViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/ProfilePhotoCropDialog.kt', 'web/src/features/settings/ProfilePhotoCropSheet.tsx'],
  ['settings', 'ios/FastGym/ProfileSettingsSearch.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/ProfileSettingsSearch.kt', 'web/src/features/settings/ProfileSettingsSearch.ts'],
  ['settings', 'ios/FastGym/ProfileSettingsCoachView.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/SettingsScreen.kt', 'web/src/features/settings/ProfileSettingsCoachSheet.tsx'],
  ['settings', 'ios/FastGym/BodyWeightView.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/BodyWeightScreen.kt', 'web/src/features/settings/BodyWeightSheet.tsx'],
  ['settings', 'ios/FastGym/CoachMemorySettingsViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/CoachMemorySettingsScreen.kt', 'web/src/features/settings/CoachMemorySettingsSheet.tsx'],
  ['settings', 'ios/FastGym/ActivityColorViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/ActivityColorScreen.kt', 'web/src/features/settings/ActivityColorSheet.tsx'],
  ['settings', 'ios/FastGym/OneRepMaxViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/OneRepMaxScreen.kt', 'web/src/features/settings/OneRepMaxSheet.tsx'],
  ['settings', 'ios/FastGym/ThousandClubViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/ThousandClubScreen.kt', 'web/src/features/settings/ThousandClubSheet.tsx'],
  ['settings', 'ios/FastGym/WeeklyTargetSettingsViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/WeeklyTargetsScreen.kt', 'web/src/features/settings/WeeklyTargetsSheet.tsx'],
  ['settings', 'ios/FastGym/TrainingSetupView.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/TrainingSetupScreen.kt', 'web/src/features/settings/TrainingSetupSheet.tsx'],
  ['settings', 'ios/FastGym/PoliciesViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/PoliciesScreen.kt', 'web/src/features/settings/PoliciesSheet.tsx'],
  ['settings', 'ios/FastGym/BadgesViewController.swift', 'android/core/model/src/main/kotlin/space/sgym/core/model/Badges.kt', 'web/src/features/settings/BadgesScreen.tsx'],
  ['settings', 'ios/FastGym/YearInTrainingViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/YearInTrainingScreen.kt', 'web/src/features/settings/YearInTrainingScreen.tsx'],
  ['settings', 'ios/FastGym/AppVersionReport.swift', 'android/core/data/src/main/kotlin/space/sgym/core/data/AppVersionReporter.kt', 'web/src/features/settings/app-version-report.ts'],
  ['settings', 'ios/FastGym/WorkoutDataExport.swift', 'android/core/data/src/main/kotlin/space/sgym/core/data/WorkoutDataExport.kt', 'web/src/features/settings/workout-export.ts'],
  ['settings', 'ios/FastGym/WorkoutImportViewController.swift', 'android/feature/settings/src/main/kotlin/space/sgym/feature/settings/WorkoutImportDialog.kt', 'web/src/features/settings/WorkoutImportSheet.tsx'],
]

const DISALLOWED_WEB_ROOT_FILES = [
  'web/src/HomeDashboard.tsx',
  'web/src/DetailPages.tsx',
  'web/src/SessionEditor.tsx',
  'web/src/LeaderboardPage.tsx',
  'web/src/AuthScreen.tsx',
]

const errors = []

for (const domain of FEATURE_DOMAINS) {
  const iosDir = path.join(root, 'ios/FastGym/features', domain)
  const androidDir = path.join(root, 'android/feature', domain)
  const webDir = path.join(root, 'web/src/features', domain)
  if (!fs.existsSync(iosDir)) errors.push(`Missing iOS feature folder: ios/FastGym/features/${domain}`)
  if (!fs.existsSync(androidDir)) errors.push(`Missing Android feature folder: android/feature/${domain}`)
  if (!fs.existsSync(webDir)) errors.push(`Missing Web feature folder: web/src/features/${domain}`)
}

for (const [domain, iosPath, androidPath, webPath] of PARITY_FILES) {
  for (const [platform, relPath] of [['iOS', iosPath], ['Android', androidPath], ['Web', webPath]]) {
    if (!fs.existsSync(path.join(root, relPath))) {
      errors.push(`[${domain}] Missing ${platform} file: ${relPath}`)
    }
  }
}

for (const relPath of DISALLOWED_WEB_ROOT_FILES) {
  if (fs.existsSync(path.join(root, relPath))) {
    errors.push(`Legacy root monolith should not exist: ${relPath}`)
  }
}

if (errors.length > 0) {
  console.error('Platform parity check failed:\n' + errors.map((e) => `  - ${e}`).join('\n'))
  process.exit(1)
}

console.log(`Platform parity check passed: ${FEATURE_DOMAINS.length} aligned feature domains, ${PARITY_FILES.length} 3-way file mappings verified.`)

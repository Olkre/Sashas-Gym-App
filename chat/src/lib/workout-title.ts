import type { WorkoutSession } from "./sse"

// Session reads currently include exercise names, but no muscle metadata.
// Use recognizable movement names for display only; never rename saved data.
const MUSCLE_PATTERNS: [string, RegExp][] = [
  ["Chest", /bench|chest|pec\b|fly|flies|push[ -]?up|dip\b/],
  ["Shoulders", /shoulder|overhead.*press|military.*press|arnold.*press|delt|lateral raise|front raise|face pull/],
  ["Back", /row|pull[ -]?up|chin[ -]?up|pull[ -]?down|pulldown|lat\b|shrug/],
  ["Biceps", /bicep|(?<!leg )(?<!hamstring )curl/],
  ["Triceps", /tricep|pushdown|push down|skull.?crusher/],
  ["Legs", /squat|lunge|leg\b|calf|calves|hamstring|quad|glute|hip thrust|deadlift|step[ -]?up/],
  ["Core", /ab\b|abs\b|crunch|plank|sit[ -]?up|leg raise|knee raise|russian twist/],
]

export function workoutTitle(data: Pick<WorkoutSession, "title" | "exercises">) {
  const title = data.title?.trim()
  if (title && !/^(?:(?:untitled|new)\s+)?(?:workout|session)$/i.test(title))
    return title

  const muscles = new Set<string>()
  for (const exercise of data.exercises) {
    const name = exercise.name.toLowerCase()
    // Leg raises train the core, rather than the legs.
    if (/leg raise|knee raise/.test(name)) {
      muscles.add("Core")
      continue
    }
    for (const [muscle, pattern] of MUSCLE_PATTERNS) {
      if (pattern.test(name)) muscles.add(muscle)
    }
  }
  const upper = ["Chest", "Shoulders", "Back", "Biceps", "Triceps"].filter(
    (muscle) => muscles.has(muscle)
  )
  if (muscles.has("Legs") && upper.length) return "Full body"
  if (upper.length > 2 && !muscles.has("Core")) return "Upper body"
  if (muscles.size) return [...muscles].join(", ")
  if (data.exercises.some((exercise) => exercise.exerciseType === "cardio"))
    return "Cardio"
  return "Training session"
}

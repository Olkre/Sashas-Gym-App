import { v } from "convex/values";

import { internalMutation, internalQuery } from "./_generated/server";

const icons = {
  absMachine: "ExerciseIcons/absmachine",
  barbell: "ExerciseIcons/barbell",
  barbellRow: "ExerciseIcons/barbellrow",
  bench: "ExerciseIcons/bench",
  benchPress: "ExerciseIcons/benchpress",
  bodyweight: "ExerciseIcons/bodyweight",
  bouldering: "ExerciseIcons/bouldering",
  cable: "ExerciseIcons/cable",
  cableRow: "ExerciseIcons/cablerow",
  cardio: "figure.run",
  calfExtensionMachine: "ExerciseIcons/calfextensionmachine",
  dipStation: "ExerciseIcons/dipstation",
  dumbbell: "dumbbell.fill",
  facePull: "ExerciseIcons/facepull",
  gluteLift: "ExerciseIcons/glutelift",
  hammerCurl: "ExerciseIcons/hammercurl",
  hipAbductionAdduction: "ExerciseIcons/hipabductionadduction",
  inclinePress: "ExerciseIcons/inclinedumbbellpress",
  kettlebell: "ExerciseIcons/kettlebell",
  kneelingSingleCableLatPulldown: "ExerciseIcons/kneelingsinglecablelatpulldown",
  latPulldown: "ExerciseIcons/latpulldown",
  lateralDumbbellRaise: "ExerciseIcons/lateraldumbbellraise",
  legCurl: "ExerciseIcons/legcurl",
  legExtension: "ExerciseIcons/legextension",
  legPress: "ExerciseIcons/legpress",
  machine: "ExerciseIcons/machine",
  overheadPress: "ExerciseIcons/overheadpress",
  pecDeck: "ExerciseIcons/pecdeck",
  pullUpBar: "ExerciseIcons/pullupbar",
  seatedOverheadShoulderPress: "ExerciseIcons/seatedoverheadshoulderpress",
  singleArmDumbbellPreacherCurl: "ExerciseIcons/singlearmdumbbellpreachercurl",
  singleArmMtsRow: "ExerciseIcons/singlearmmtsrow",
  smithMachine: "ExerciseIcons/smithmachine",
  squat: "ExerciseIcons/squat",
  stretch: "ExerciseIcons/stretch",
  tricepOverheadExtension: "ExerciseIcons/tricepoverheadextension",
} as const;

const legacyCardioIcon = "ExerciseIcons/cardio";
const cardioSystemIcon = "figure.run";

const specificExerciseIcons = {
  "Abs Machine": icons.absMachine,
  "Alternate Hammer Curls": icons.hammerCurl,
  Bouldering: icons.bouldering,
  "Calf extension": icons.calfExtensionMachine,
  "Face Pull (Cable)": icons.facePull,
  "glute lift": icons.gluteLift,
  "Hammer Curl": icons.hammerCurl,
  "Hip Abduction": icons.hipAbductionAdduction,
  "hip adduction": icons.hipAbductionAdduction,
  "Kneeled lat pull down": icons.kneelingSingleCableLatPulldown,
  "Lateral Dumbbell Raise": icons.lateralDumbbellRaise,
  "Leg Curl (Machine)": icons.legCurl,
  "Leg Extension (Machine)": icons.legExtension,
  "Lying Leg Curl": icons.legCurl,
  "Lying Leg Curls": icons.legCurl,
  "Overhead Dumbbell Shoulder Press": icons.seatedOverheadShoulderPress,
  "Prone Leg Curl": icons.legCurl,
  "Seated Cable Row": icons.cableRow,
  "Seated Hammer Curls": icons.hammerCurl,
  "seated leg curl": icons.legCurl,
  "Single arm mts row": icons.singleArmMtsRow,
  "Single Dumbbell Preacher Curl": icons.singleArmDumbbellPreacherCurl,
  "Single Leg Extension": icons.legExtension,
  "Tricep Overhead Extension (Dumbbell)": icons.tricepOverheadExtension,
  "Tricep Overhead Extensions (Cable)": icons.tricepOverheadExtension,
} as const;

type ExerciseType =
  | "machine"
  | "dumbbell"
  | "barbell"
  | "smith"
  | "cable"
  | "calisthenics"
  | "holds"
  | "general"
  | "cardio"
  | "activity";

function includesAny(value: string, terms: string[]) {
  return terms.some((term) => value.includes(term));
}

function iconForExercise(name: string, exerciseType: ExerciseType) {
  const normalized = name.trim().toLowerCase().replaceAll("‑", "-");

  // Deliberately leave test/placeholder records for manual review.
  if (
    normalized === "testing" ||
    normalized === "dvdv" ||
    normalized === "new test exercise"
  ) {
    return null;
  }

  // Exercise-specific illustrations take precedence over equipment categories.
  if (normalized === "archer pull") return icons.pullUpBar;
  if (
    includesAny(normalized, ["incline", "inclined"]) &&
    includesAny(normalized, ["press", "bench"])
  ) {
    return icons.inclinePress;
  }
  if (includesAny(normalized, ["lat pulldown", "lat pull down", "front pull down"])) {
    return icons.latPulldown;
  }
  if (normalized.includes("leg press")) return icons.legPress;
  if (normalized.includes("squat")) return icons.squat;
  if (normalized === "hanging leg raises") return icons.pullUpBar;
  if (normalized.includes("skull crusher")) return icons.barbell;
  if (
    includesAny(normalized, ["barbell row", "barbbell row"]) ||
    (normalized.includes("bent over") && normalized.includes("row"))
  ) {
    return icons.barbellRow;
  }
  if (
    includesAny(normalized, [
      "overhead press",
      "overhead shoulder press",
      "shoulder press",
      "arnold press",
      "cuban press",
      "press behind neck",
    ])
  ) {
    return icons.overheadPress;
  }
  if (
    includesAny(normalized, [
      "bench press",
      "chest press",
      "flat dumbbell press",
      "svend press",
    ])
  ) {
    return icons.benchPress;
  }
  if (
    includesAny(normalized, [
      "pec fly",
      "pec deck",
      "chest fly",
      "dumbbell fly",
      "dumbbell flyes",
      "butterfly",
    ])
  ) {
    return icons.pecDeck;
  }

  // Equipment and stations with distinctive silhouettes.
  if (includesAny(normalized, ["pull-up", "pull up", "pullup", "chin-up", "chin up", "muscle up"])) {
    return icons.pullUpBar;
  }
  if (normalized.includes("dip")) return icons.dipStation;
  if (includesAny(normalized, ["kettlebell", "kettle bell"])) return icons.kettlebell;
  if (exerciseType === "smith" || normalized.includes("smith")) return icons.smithMachine;
  if (
    exerciseType === "cable" ||
    includesAny(normalized, ["cable", "pushdown", "pull-down", "pulldown", "rope"])
  ) {
    return icons.cable;
  }
  if (
    exerciseType === "machine" ||
    includesAny(normalized, [
      "machine",
      "mts ",
      "hammer strength",
      "hammerstrength",
      "pec deck",
      "hip abduction",
      "hip adduction",
      "inner thigh",
      "outer thigh",
      "leg curl",
      "leg extension",
      "calf extension",
      "calf press",
      "calf raise (seated)",
      "torso rotation",
      "diverging seated row",
      "wide grip seated row",
      "lower back extension",
    ])
  ) {
    return icons.machine;
  }
  if (
    exerciseType === "dumbbell" ||
    includesAny(normalized, ["dumbbell", "dumbell", "weighted suitcase"])
  ) {
    return icons.dumbbell;
  }
  if (
    exerciseType === "barbell" ||
    includesAny(normalized, [
      "barbell",
      "barbel",
      "ez bar",
      "easy bar",
      "deadlift",
      "plate around",
    ])
  ) {
    return icons.barbell;
  }
  if (normalized.includes("bench")) return icons.bench;
  if (normalized.includes("rear delt") && normalized.includes("fly")) {
    return icons.pecDeck;
  }
  if (normalized.includes("lateral raise")) return icons.dumbbell;

  // Movement families that are still represented well by a generic icon.
  if (
    exerciseType === "cardio" ||
    includesAny(normalized, ["running", "cycling", "swimming", "rowing"])
  ) {
    return icons.cardio;
  }
  if (
    exerciseType === "holds" ||
    includesAny(normalized, ["stretch", "plank", "hang"])
  ) {
    return icons.stretch;
  }
  if (
    exerciseType === "calisthenics" ||
    includesAny(normalized, [
      "push-up",
      "push up",
      "crunch",
      "leg raise",
      "leg lift",
      "dragon",
      "ab rollout",
      "dead bug",
      "toe tap",
      "in & out",
      "ukrainian twist",
      "depth jump",
      "tuck jump",
    ])
  ) {
    return icons.bodyweight;
  }
  if (includesAny(normalized, ["hip thrust", "step up"])) return icons.bench;

  if (normalized === "basketball" || normalized === "goalkeeper training") {
    return icons.cardio;
  }
  if (normalized === "bouldering") return icons.bodyweight;
  if (exerciseType === "activity") return icons.cardio;

  return null;
}

/**
 * One-off, idempotent data migration for assigning the most relevant available
 * icon to every active exercise. Run with dryRun=true first to inspect results.
 */
export const assignExerciseIcons = internalMutation({
  args: {
    dryRun: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const dryRun = args.dryRun ?? true;
    const exercises = await ctx.db.query("exercises").collect();
    const assignments: Array<{ name: string; icon: string }> = [];
    const unresolved: Array<{ name: string; exerciseType: ExerciseType }> = [];
    let unchanged = 0;

    for (const exercise of exercises) {
      if (exercise.isArchived) continue;

      const icon = iconForExercise(exercise.name, exercise.exerciseType);
      if (!icon) {
        unresolved.push({
          name: exercise.name,
          exerciseType: exercise.exerciseType,
        });
        continue;
      }

      assignments.push({ name: exercise.name, icon });
      if (exercise.icon === icon) {
        unchanged += 1;
      } else if (!dryRun) {
        await ctx.db.patch(exercise._id, {
          icon,
          updatedAt: Date.now(),
        });
      }
    }

    assignments.sort((a, b) => a.name.localeCompare(b.name));
    unresolved.sort((a, b) => a.name.localeCompare(b.name));

    return {
      dryRun,
      activeExercises: assignments.length + unresolved.length,
      assigned: assignments.length,
      changed: dryRun ? null : assignments.length - unchanged,
      unchanged,
      unresolved,
      assignments,
    };
  },
});

/**
 * Assign the exercise-specific illustrations added after the general icon
 * migration. Exact-name matching keeps this migration narrowly scoped.
 */
export const assignSpecificExerciseIcons = internalMutation({
  args: {
    dryRun: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const dryRun = args.dryRun ?? true;
    const assignments = [];
    const missing = [];

    for (const [name, icon] of Object.entries(specificExerciseIcons)) {
      const exercise = await ctx.db
        .query("exercises")
        .withIndex("by_name", (q) => q.eq("name", name))
        .first();

      if (!exercise || exercise.isArchived) {
        missing.push(name);
        continue;
      }

      const changed = exercise.icon !== icon;
      assignments.push({
        name,
        previousIcon: exercise.icon ?? null,
        icon,
        changed,
      });

      if (changed && !dryRun) {
        await ctx.db.patch(exercise._id, {
          icon,
          updatedAt: Date.now(),
        });
      }
    }

    return {
      dryRun,
      changed: assignments.filter((assignment) => assignment.changed).length,
      missing,
      assignments,
    };
  },
});

/**
 * Replace the retired custom cardio illustration with the SF Symbols running
 * icon while preserving every exercise's other metadata.
 */
export const normalizeLegacyCardioIcons = internalMutation({
  args: {
    dryRun: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const dryRun = args.dryRun ?? true;
    const exercises = await ctx.db.query("exercises").collect();
    const matches = exercises.filter((exercise) => exercise.icon === legacyCardioIcon);

    if (!dryRun) {
      for (const exercise of matches) {
        await ctx.db.patch(exercise._id, {
          icon: cardioSystemIcon,
          updatedAt: Date.now(),
        });
      }
    }

    return {
      dryRun,
      matched: matches.length,
      updated: dryRun ? 0 : matches.length,
      exercises: matches.map((exercise) => ({
        name: exercise.name,
        exerciseType: exercise.exerciseType,
      })),
    };
  },
});

/** Read back persisted icon values from the dashboard or CLI. */
export const listExerciseIcons = internalQuery({
  args: {},
  handler: async (ctx) => {
    const exercises = await ctx.db.query("exercises").collect();
    return exercises
      .filter((exercise) => !exercise.isArchived)
      .map((exercise) => ({
        name: exercise.name,
        exerciseType: exercise.exerciseType,
        icon: exercise.icon ?? null,
      }))
      .sort((a, b) => a.name.localeCompare(b.name));
  },
});

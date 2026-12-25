export interface MuscleSession {
  id: number;
  name: string;
  activation_level: number;
  sets_count: number;
  sessions: string[];
}

export interface MuscleUsageData {
  id: number;
  name: string;
  total_exercises: number;
  total_sets: number;
  activation_weighted_sets?: number;
  exercises: MuscleSession[];
}

export interface LiveSessionContributions {
  sessionId: string;
  categories: Array<{
    categoryId: string;
    name: string;
    setCount: number;
  }>;
  muscles: Array<{
    id: string;
    name: string;
    sets: number;
    activationWeightedSets: number;
    exercises: Array<{ name: string; sets: number }>;
  }>;
}

export const MUSCLE_MAP: Record<number, string> = {
  1: "Lower Chest",
  2: "Upper Chest",
  3: "Triceps",
  4: "Front Delts",
  5: "Side Delts",
  6: "Biceps",
  7: "Lats",
  8: "Rear Delts",
  9: "Forearms",
  10: "Abs",
  11: "Obliques",
  12: "Hamstrings",
  13: "Quadriceps",
  14: "Glutes",
  15: "Traps",
  16: "Calves",
  17: "Lower Back",
  18: "Neck",
};

export const MUSCLE_NAME_ALIASES: Record<string, string> = {
  back: "lats",
  lat: "lats",
  "latissimus dorsi": "lats",
  quad: "quadriceps",
  quads: "quadriceps",
  glute: "glutes",
  gluteus: "glutes",
  calf: "calves",
  calfs: "calves",
  gastrocnemius: "calves",
  soleus: "calves",
  abdominals: "abs",
  oblique: "obliques",
  "upper-chest": "upper chest",
  "lower-back": "lower back",
  "erector spinae": "lower back",
  "front deltoids": "front delts",
  "anterior deltoids": "front delts",
  "anterior delts": "front delts",
  "side deltoids": "side delts",
  "lateral deltoids": "side delts",
  "lateral delts": "side delts",
  "rear deltoids": "rear delts",
  "posterior deltoids": "rear delts",
  "posterior delts": "rear delts",
};

const MUSCLE_ID_BY_NAME = Object.entries(MUSCLE_MAP).reduce<Record<string, number>>(
  (acc, [id, name]) => {
    acc[name.toLowerCase()] = Number(id);
    return acc;
  },
  {},
);

export function resolveMuscleMapId(name: string): number | null {
  const normalized = name
    .trim()
    .toLowerCase()
    .replace(/[_-]+/g, " ")
    .replace(/\s+/g, " ");
  const canonical = MUSCLE_NAME_ALIASES[normalized] ?? normalized;
  return MUSCLE_ID_BY_NAME[canonical] ?? null;
}

export const MUSCLE_MAP_CATEGORIES: Record<string, number[]> = {
  chest: [1, 2],
  shoulders: [4, 5, 8],
  back: [7, 15, 17],
  core: [10, 11],
  "upper legs": [12, 13, 14],
};

/** Resolve broad Convex categories to every anatomical region shown by Swift. */
export function resolveMuscleMapIds(name: string): number[] {
  const normalized = name
    .trim()
    .toLowerCase()
    .replace(/[_-]+/g, " ")
    .replace(/\s+/g, " ");
  const canonical = MUSCLE_NAME_ALIASES[normalized] ?? normalized;
  const categoryIDs = MUSCLE_MAP_CATEGORIES[canonical];
  if (categoryIDs) return categoryIDs;
  const muscleID = resolveMuscleMapId(name);
  return muscleID === null ? [] : [muscleID];
}

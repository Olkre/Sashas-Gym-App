/** Pure visualization model; SGym names and anatomy share stable region IDs. */
export const muscleDefinitions = [
  ["pectoralis_major_lower", "Lower Chest"],
  ["pectoralis_major_upper", "Upper Chest"],
  ["triceps_brachii", "Triceps"],
  ["deltoid_anterior", "Front Delts"],
  ["deltoid_lateral", "Side Delts"],
  ["biceps_brachii", "Biceps"],
  ["latissimus_dorsi", "Lats"],
  ["deltoid_posterior", "Rear Delts"],
  ["forearms", "Forearms"],
  ["rectus_abdominis", "Abs"],
  ["obliques", "Obliques"],
  ["hamstrings", "Hamstrings"],
  ["quadriceps", "Quadriceps"],
  ["gluteus_maximus", "Glutes"],
  ["trapezius", "Traps"],
  ["calves", "Calves"],
  ["erector_spinae", "Lower Back"],
  ["neck", "Neck"],
] as const;
export type MuscleData = {
  muscleId: string;
  value: number;
  maxValue?: number;
  label?: string;
  metadata?: Record<string, unknown>;
};
export type BodyMap = {
  title: string;
  gender: "male" | "female";
  data: MuscleData[];
  days?: number;
  workouts?: number;
  period?: { start: string; end: string };
};
export type BodymapOptions = {
  view?: "front" | "back" | "both";
  mode?: "activation" | "trainingVolume" | "recovery" | "strength" | "anatomy";
  colorScale?:
    "heatmap" | "diverging" | "categorical" | "status" | "monochrome";
  minValue?: number;
  maxValue?: number;
  interactive?: boolean;
  showLabels?: boolean;
  showLegend?: boolean;
  syncSelection?: boolean;
  selectedMuscles?: string[];
  normalization?: "none" | "perDay" | "perWorkout";
};
export type BodymapConfiguration = {
  visualization: "single" | "comparison" | "difference";
  maps: BodyMap[];
  options: BodymapOptions;
};

/** Select the sole map shown by the compact MCP app, preferring male anatomy. */
export function bodymapForDisplay(
  maps: readonly BodyMap[],
): BodyMap | undefined {
  return maps.find((map) => map.gender === "male") ?? maps[0];
}

export function canonicalMuscleIds(name: string): string[] {
  const key = name
    .trim()
    .toLowerCase()
    .replace(/[_-]+/g, " ")
    .replace(/\s+/g, " ");
  const groups: Record<string, number[]> = {
    chest: [0, 1],
    "pectoralis major": [0, 1],
    shoulders: [3, 4, 7],
    deltoids: [3, 4, 7],
    back: [6, 14, 16],
    core: [9, 10],
    legs: [11, 12, 13, 15],
    "upper legs": [11, 12, 13],
    arms: [2, 5, 8],
  };
  if (groups[key]) return groups[key].map((i) => muscleDefinitions[i][0]);
  const aliases: Record<string, string> = {
    lat: "lats",
    quads: "quadriceps",
    quad: "quadriceps",
    glutes: "gluteus maximus",
    gluteus: "gluteus maximus",
    calf: "calves",
    gastrocnemius: "calves",
    soleus: "calves",
    abdominals: "abs",
    oblique: "obliques",
    "front deltoids": "front delts",
    "anterior deltoids": "front delts",
    "side deltoids": "side delts",
    "lateral deltoids": "side delts",
    "rear deltoids": "rear delts",
    "posterior deltoids": "rear delts",
  };
  const canonical = aliases[key] ?? key;
  const found = muscleDefinitions.find(
    ([id, label]) =>
      id.replace(/_/g, " ") === canonical || label.toLowerCase() === canonical,
  );
  return found ? [found[0]] : [];
}

/** Reject unknown IDs and overlapping aliases rather than silently losing data. */
export function canonicalData(data: MuscleData[]): MuscleData[] {
  if (data.length > 100)
    throw new Error("A map accepts at most 100 muscle values.");
  const rows = new Map<string, MuscleData>();
  for (const row of data) {
    if (
      !Number.isFinite(row.value) ||
      (row.maxValue !== undefined &&
        (!Number.isFinite(row.maxValue) || row.maxValue <= 0))
    )
      throw new Error(
        "Muscle values must be finite; maxValue must be positive.",
      );
    const ids = canonicalMuscleIds(row.muscleId);
    if (!ids.length) throw new Error(`Unknown muscle ID: ${row.muscleId}`);
    for (const muscleId of ids) {
      if (rows.has(muscleId))
        throw new Error(`Duplicate muscle value: ${muscleId}`);
      rows.set(muscleId, { ...row, muscleId });
    }
  }
  return [...rows.values()];
}

export function prepareBodymaps(
  config: BodymapConfiguration,
): BodymapConfiguration {
  if (!config.maps.length || config.maps.length > 4)
    throw new Error("Supply one to four maps.");
  if (config.visualization === "single" && config.maps.length !== 1)
    throw new Error("Single visualization requires one map.");
  if (config.visualization !== "single" && config.maps.length < 2)
    throw new Error("Comparison requires at least two maps.");
  if (config.visualization === "difference" && config.maps.length !== 2)
    throw new Error("Difference requires baseline then comparison.");
  const options = { ...config.options };
  options.colorScale ??=
    options.mode === "recovery"
      ? "status"
      : options.mode === "anatomy"
        ? "monochrome"
        : "heatmap";
  const normalization = options.normalization ?? "none";
  let maps = config.maps.map((map) => {
    if (map.days !== undefined && (!Number.isFinite(map.days) || map.days <= 0))
      throw new Error("Supplied days must be positive and finite.");
    if (
      map.workouts !== undefined &&
      (!Number.isInteger(map.workouts) || map.workouts < 0)
    )
      throw new Error("Supplied workouts must be a non-negative integer.");
    const divisor =
      normalization === "perDay"
        ? map.days
        : normalization === "perWorkout"
          ? map.workouts
          : 1;
    if (divisor === undefined || !Number.isFinite(divisor) || divisor <= 0)
      throw new Error(
        `Positive ${normalization === "perDay" ? "days" : "workouts"} required for normalization (including empty periods).`,
      );
    return {
      ...map,
      data: canonicalData(map.data).map((row) => ({
        ...row,
        value: row.value / divisor,
        ...(row.maxValue === undefined
          ? {}
          : { maxValue: row.maxValue / divisor }),
      })),
    };
  });
  if (options.selectedMuscles)
    options.selectedMuscles = [
      ...new Set(
        options.selectedMuscles.flatMap((name) => {
          const ids = canonicalMuscleIds(name);
          if (!ids.length)
            throw new Error(`Unknown selected muscle ID: ${name}`);
          return ids;
        }),
      ),
    ];
  if (config.visualization === "difference") {
    const [baseline, comparison] = maps;
    const before = new Map(
      baseline.data.map((row) => [row.muscleId, row.value]),
    );
    const after = new Map(
      comparison.data.map((row) => [row.muscleId, row.value]),
    );
    maps = [
      {
        ...comparison,
        title: `${comparison.title} − ${baseline.title}`,
        data: [...new Set([...before.keys(), ...after.keys()])].map(
          (muscleId) => ({
            muscleId,
            value: (after.get(muscleId) ?? 0) - (before.get(muscleId) ?? 0),
            metadata: {
              baseline: before.get(muscleId) ?? 0,
              comparison: after.get(muscleId) ?? 0,
            },
          }),
        ),
      },
    ];
    options.colorScale = "diverging";
  }
  const values = maps.flatMap((map) => map.data.map((row) => row.value));
  const diverging = options.colorScale === "diverging";
  const extent = Math.max(1, ...values.map(Math.abs));
  options.minValue ??= diverging ? -extent : 0;
  options.maxValue ??= extent;
  if (
    !Number.isFinite(options.minValue) ||
    !Number.isFinite(options.maxValue) ||
    options.maxValue <= options.minValue ||
    (diverging && !(options.minValue < 0 && options.maxValue > 0))
  )
    throw new Error(
      "Color bounds must be finite and increasing; diverging bounds must straddle zero.",
    );
  // Values are normalized once here, never again by the renderer.
  return { ...config, maps, options };
}

export function muscleColor(
  value: number | undefined,
  options: BodymapOptions,
  index: number,
  maxValue?: number,
): string {
  if (value === undefined) return "#dfe5ed";
  const scale = options.colorScale ?? "heatmap";
  const low = options.minValue ?? 0,
    high = options.maxValue ?? 1;
  const divisor =
    maxValue !== undefined && maxValue > low ? maxValue - low : high - low;
  const ratio = Math.max(0, Math.min(1, (value - low) / divisor));
  if (scale === "categorical")
    return ["#2563eb", "#ea580c", "#7c3aed", "#059669", "#db2777"][index % 5];
  if (scale === "monochrome") return value === 0 ? "#dfe5ed" : "#4779ef";
  if (scale === "status")
    return ratio < 0.34 ? "#dc2626" : ratio < 0.67 ? "#d97706" : "#16a34a";
  const from = [223, 229, 237];
  const to =
    scale === "diverging"
      ? value < 0
        ? [37, 99, 235]
        : [234, 88, 12]
      : [234, 88, 12];
  const amount =
    scale === "diverging"
      ? Math.min(1, Math.abs(value) / (value < 0 ? Math.abs(low) : high))
      : ratio;
  return `rgb(${from.map((v, i) => Math.round(v + (to[i] - v) * amount)).join(", ")})`;
}

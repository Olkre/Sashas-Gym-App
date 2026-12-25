import { v } from "convex/values";

export const bodymapGenderValidator = v.union(
  v.literal("male"),
  v.literal("female"),
);
export const muscleDataValidator = v.object({
  muscleId: v.string(),
  value: v.number(),
  maxValue: v.optional(v.number()),
  label: v.optional(v.string()),
  metadata: v.optional(v.record(v.string(), v.any())),
});
export const bodymapPeriodValidator = v.object({
  start: v.string(),
  end: v.string(),
});
export const bodymapOptionsValidator = v.object({
  view: v.optional(
    v.union(v.literal("front"), v.literal("back"), v.literal("both")),
  ),
  mode: v.optional(
    v.union(
      v.literal("activation"),
      v.literal("trainingVolume"),
      v.literal("recovery"),
      v.literal("strength"),
      v.literal("anatomy"),
    ),
  ),
  colorScale: v.optional(
    v.union(
      v.literal("heatmap"),
      v.literal("diverging"),
      v.literal("categorical"),
      v.literal("status"),
      v.literal("monochrome"),
    ),
  ),
  minValue: v.optional(v.number()),
  maxValue: v.optional(v.number()),
  interactive: v.optional(v.boolean()),
  showLabels: v.optional(v.boolean()),
  showLegend: v.optional(v.boolean()),
  syncSelection: v.optional(v.boolean()),
  selectedMuscles: v.optional(v.array(v.string())),
  normalization: v.optional(
    v.union(v.literal("none"), v.literal("perDay"), v.literal("perWorkout")),
  ),
});
export const bodymapMapValidator = v.object({
  title: v.optional(v.string()),
  gender: v.optional(bodymapGenderValidator),
  period: v.optional(bodymapPeriodValidator),
  exerciseName: v.optional(v.string()),
  data: v.optional(v.array(muscleDataValidator)),
  days: v.optional(v.number()),
  workouts: v.optional(v.number()),
});
export const bodymapArgs = {
  mode: v.optional(v.union(v.literal("weekly"), v.literal("exercise"))),
  exerciseName: v.optional(v.string()),
  days: v.optional(v.number()),
  gender: v.optional(bodymapGenderValidator),
  visualization: v.optional(
    v.union(
      v.literal("single"),
      v.literal("comparison"),
      v.literal("difference"),
    ),
  ),
  maps: v.optional(v.array(bodymapMapValidator)),
  options: v.optional(bodymapOptionsValidator),
};
export const bodymapDataResultValidator = v.object({
  title: v.string(),
  gender: bodymapGenderValidator,
  data: v.array(muscleDataValidator),
  days: v.optional(v.number()),
  workouts: v.optional(v.number()),
  period: v.optional(bodymapPeriodValidator),
});
export const bodymapResultValidator = v.object({
  resourceUri: v.string(),
  visualization: v.string(),
  maps: v.array(
    v.object({
      title: v.string(),
      gender: bodymapGenderValidator,
      data: v.array(muscleDataValidator),
      days: v.optional(v.number()),
      workouts: v.optional(v.number()),
      period: v.optional(bodymapPeriodValidator),
    }),
  ),
  options: bodymapOptionsValidator,
});

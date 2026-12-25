import { v } from "convex/values";

export const memoryKind = v.union(v.literal("reason"), v.literal("preference"), v.literal("constraint"));
const memoryFields = { id: v.string(), kind: memoryKind, text: v.string(), updatedAt: v.number() };
export const memoryEntry = v.object(memoryFields);

export const trainingSetupFields = {
  goal: { label: "Training goal", kind: "reason" },
  experience: { label: "Training experience", kind: "preference" },
  days: { label: "Preferred training days per week", kind: "constraint" },
  equipment: { label: "Available equipment", kind: "constraint" },
  favorites: { label: "Favorite exercises", kind: "preference" },
  weightLb: { label: "Body weight reported at setup", kind: "preference", unit: " lb" },
  heightCm: { label: "Height", kind: "preference", unit: " cm" },
} as const;

const trainingSetupField = v.union(
  v.literal("goal"), v.literal("experience"), v.literal("days"), v.literal("equipment"),
  v.literal("favorites"), v.literal("weightLb"), v.literal("heightCm"),
);

export const storedMemoryEntry = v.object({
  ...memoryFields,
  setup: v.optional(v.object({ field: trainingSetupField, value: v.string() })),
});

import { v, type Infer } from "convex/values";

export const workoutReaction = v.union(v.literal("like"), v.literal("strong"), v.literal("fire"));
export const workoutReactionCounts = v.object({ like: v.number(), strong: v.number(), fire: v.number() });
export type WorkoutReaction = Infer<typeof workoutReaction>;

import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import { mutation, query } from "./_generated/server";
import { getGuestAwareUserId } from "./guest";

const onboardingGoalPresets = {
  female: {
    beginner: {
      Chest: 6,
      Back: 8,
      Shoulders: 6,
      Biceps: 4,
      Triceps: 4,
      "Upper Legs": 12,
      Calves: 6,
      Core: 8,
      Forearms: 2,
    },
    committed: {
      Chest: 8,
      Back: 12,
      Shoulders: 8,
      Biceps: 6,
      Triceps: 6,
      "Upper Legs": 16,
      Calves: 8,
      Core: 12,
      Forearms: 4,
    },
    advanced: {
      Chest: 10,
      Back: 16,
      Shoulders: 12,
      Biceps: 8,
      Triceps: 8,
      "Upper Legs": 20,
      Calves: 10,
      Core: 16,
      Forearms: 6,
    },
  },
  male: {
    beginner: {
      Chest: 8,
      Back: 8,
      Shoulders: 6,
      Biceps: 6,
      Triceps: 6,
      "Upper Legs": 8,
      Calves: 4,
      Core: 6,
      Forearms: 4,
    },
    committed: {
      Chest: 12,
      Back: 12,
      Shoulders: 10,
      Biceps: 8,
      Triceps: 8,
      "Upper Legs": 12,
      Calves: 6,
      Core: 8,
      Forearms: 6,
    },
    advanced: {
      Chest: 16,
      Back: 16,
      Shoulders: 14,
      Biceps: 12,
      Triceps: 12,
      "Upper Legs": 16,
      Calves: 8,
      Core: 12,
      Forearms: 8,
    },
  },
} as const;

export const muscleGoalOnboardingTemplates = query({
  args: {},
  handler: async (ctx) => {
    const categories = await ctx.db
      .query("muscleGroupCategories")
      .withIndex("by_order")
      .collect();

    return Object.entries(onboardingGoalPresets).map(([gender, levels]) => ({
      gender,
      levels: Object.entries(levels).map(([level, targets]) => ({
        level,
        goals: categories.map((category) => ({
          categoryId: category._id,
          name: category.name,
          description: category.description ?? "",
          targetSets:
            targets[category.name as keyof typeof targets] ??
            category.goalSetsPerWeek,
        })),
      })),
    }));
  },
});

export const muscleGoals = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];

    const [categories, userGoals] = await Promise.all([
      ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
      ctx.db
        .query("userGoals")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .collect(),
    ]);

    const activeMuscleGoals = userGoals.filter(
      (goal) => goal.goalType === "muscle" && goal.categoryId,
    );

    const goalByCategory = new Map<
      string,
      { targetValue: number; isCustom: boolean; updatedAt: number }
    >();
    for (const goal of activeMuscleGoals) {
      const key = String(goal.categoryId);
      const existing = goalByCategory.get(key);
      // Prefer the most recently updated goal if there are duplicates.
      if (!existing || goal.updatedAt > existing.updatedAt) {
        goalByCategory.set(key, {
          targetValue: goal.targetValue,
          isCustom: true,
          updatedAt: goal.updatedAt,
        });
      }
    }

    return categories.map((category) => {
      const key = String(category._id);
      const override = goalByCategory.get(key);
      const targetSets = override?.targetValue ?? category.goalSetsPerWeek;
      const isCustom = override?.isCustom ?? false;
      return {
        categoryId: category._id,
        name: category.name,
        description: category.description ?? "",
        targetSets,
        isCustom,
      };
    });
  },
});

export const setMuscleGoals = mutation({
  args: {
    goals: v.array(
      v.object({
        categoryId: v.id("muscleGroupCategories"),
        targetSets: v.number(),
      }),
    ),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const now = Date.now();
    const seenCategoryIds = new Set<string>();
    for (const goal of args.goals) {
      const categoryKey = String(goal.categoryId);
      if (seenCategoryIds.has(categoryKey)) {
        throw new Error("Each muscle category can have only one goal");
      }
      seenCategoryIds.add(categoryKey);
      if (!Number.isFinite(goal.targetSets) || goal.targetSets < 0 || goal.targetSets > 1000) {
        throw new Error("Target sets must be between 0 and 1000");
      }
      if (!(await ctx.db.get(goal.categoryId))) {
        throw new Error("Muscle category not found");
      }
    }

    // Remove existing muscle goals for this user to simplify state.
    const existing = await ctx.db
      .query("userGoals")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();

    for (const goal of existing) {
      if (goal.goalType === "muscle") {
        await ctx.db.delete(goal._id);
      }
    }

    // Insert new active goals.
    for (const goal of args.goals) {
      await ctx.db.insert("userGoals", {
        userId,
        isActive: true,
        goalType: "muscle",
        targetValue: goal.targetSets,
        categoryId: goal.categoryId,
        exerciseId: undefined,
        createdAt: now,
        updatedAt: now,
      });
    }

    return { ok: true };
  },
});

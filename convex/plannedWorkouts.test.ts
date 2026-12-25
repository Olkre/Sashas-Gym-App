import { describe, expect, it } from "vitest";
import { orderUpcomingPlans } from "./plannedWorkouts";

describe("planned workout ordering", () => {
  const plan = (scheduledFor: string | undefined, createdAt: number) => ({ scheduledFor, createdAt, exercises: [1] });
  it("puts today's plan before a newer future plan, then the next date and undated plans", () => {
    const today = plan("2026-11-24", 1);
    const thursday = plan("2026-11-26", 3);
    const later = plan("2026-11-27", 4);
    const undated = plan(undefined, 5);
    const past = plan("2026-11-23", 6);
    expect(orderUpcomingPlans([thursday, undated, past, later, today], "2026-11-24"))
      .toEqual([today, thursday, later, undated]);
    expect(orderUpcomingPlans([later, thursday], "2026-11-24")[0]).toBe(thursday);
  });
});

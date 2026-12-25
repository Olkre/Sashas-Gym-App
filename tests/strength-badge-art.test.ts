import { describe, expect, it } from "vitest";
import {
  PLATE_STEEL,
  layoutBounds,
  loadedPlateCount,
  plateColor,
  plateRank,
  plateSummary,
  platesPerSide,
  strengthBadgeLayout,
  strengthBadgeSetting,
} from "../web/src/features/settings/strength-badge-art";

/** Plate milestones from `convex/badges.ts`. */
const MILESTONES: Record<string, number[]> = {
  bench: [135, 185, 225, 275, 315, 405],
  squat: [135, 225, 315, 405, 495],
  deadlift: [135, 225, 315, 405, 495, 585],
  overhead_press: [95, 135, 185, 225],
};

describe("platesPerSide", () => {
  it("breaks milestones down heaviest first on a 45 lb bar", () => {
    expect(platesPerSide(135)).toEqual([45]);
    expect(platesPerSide(185)).toEqual([45, 25]);
    expect(platesPerSide(225)).toEqual([45, 45]);
    expect(platesPerSide(315)).toEqual([45, 45, 45]);
    expect(platesPerSide(95)).toEqual([25]);
    expect(platesPerSide(495)).toEqual([45, 45, 45, 45, 45]);
    expect(platesPerSide(47.5)).toEqual([1.25]);
    expect(platesPerSide(45)).toEqual([]);
    expect(platesPerSide(20)).toEqual([]);
    expect(platesPerSide(Number.NaN)).toEqual([]);
  });

  it("uses kilogram plates on a 20 kg bar", () => {
    expect(platesPerSide(100, "kg")).toEqual([25, 15]);
    expect(platesPerSide(62.5, "kg")).toEqual([20, 1.25]);
  });

  it("reproduces every ruler step exactly", () => {
    for (let total = 45; total <= 999; total += 2.5) {
      const plates = platesPerSide(total);
      expect(45 + 2 * plates.reduce((a, b) => a + b, 0)).toBeCloseTo(total, 6);
    }
  });
});

describe("loadedPlateCount", () => {
  it("fills plates as the best lift passes each one", () => {
    const plates = platesPerSide(315);
    expect(loadedPlateCount(plates, 45, 134)).toBe(0);
    expect(loadedPlateCount(plates, 45, 135)).toBe(1);
    expect(loadedPlateCount(plates, 45, 280)).toBe(2);
    expect(loadedPlateCount(plates, 45, 400)).toBe(3);
    expect(loadedPlateCount([45, 25], 45, 160)).toBe(1);
    expect(loadedPlateCount(plates, 45, Number.NaN)).toBe(0);
  });
});

describe("strength badge scene", () => {
  it("gives only barbell lifts a setting", () => {
    expect(strengthBadgeSetting("bench")).toBe("bench");
    expect(strengthBadgeSetting("squat")).toBe("squatRack");
    expect(strengthBadgeSetting("deadlift")).toBe("floor");
    expect(strengthBadgeSetting("overhead_press")).toBe("pressRack");
    expect(strengthBadgeSetting(undefined)).toBeNull();
    expect(strengthBadgeSetting("row")).toBeNull();
  });

  it("fits every milestone inside the tile", () => {
    for (const [lift, weights] of Object.entries(MILESTONES)) {
      const setting = strengthBadgeSetting(lift)!;
      for (const weight of weights) {
        const plates = platesPerSide(weight);
        const layout = strengthBadgeLayout(setting, plates, 1, 80, 40);
        const bounds = layoutBounds(layout);
        expect(bounds.x, `${lift} ${weight}`).toBeGreaterThanOrEqual(0);
        expect(bounds.y, `${lift} ${weight}`).toBeGreaterThanOrEqual(0);
        expect(bounds.x + bounds.width, `${lift} ${weight}`).toBeLessThanOrEqual(80);
        expect(bounds.y + bounds.height, `${lift} ${weight}`).toBeLessThanOrEqual(40);
        expect(layout.plates).toHaveLength(plates.length * 2);
        expect(layout.plates.filter((plate) => plate.loaded)).toHaveLength(Math.min(2, plates.length * 2));
        for (let i = 0; i < layout.plates.length; i += 2) {
          const left = layout.plates[i].rect;
          const right = layout.plates[i + 1].rect;
          expect(left.x + left.width / 2 + right.x + right.width / 2).toBeCloseTo(80, 6);
          expect(right.x).toBeGreaterThan(layout.collars[1].x + layout.collars[1].width);
        }
      }
    }
  });

  it("uses the plate calculator colours and readable summaries", () => {
    expect(plateColor(plateRank(45))).toBe("#17408C");
    expect(plateColor(plateRank(25))).toBe("#1A6645");
    expect(plateColor(plateRank(2.5))).toBe(PLATE_STEEL);
    expect(plateSummary(platesPerSide(185))).toBe("45 + 25 lb per side");
    expect(plateSummary(platesPerSide(315))).toBe("3 × 45 lb per side");
    expect(plateSummary([])).toBeNull();
  });
});

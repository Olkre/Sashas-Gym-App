import { APPLE_SMOOTHING, generatePath } from "@lisse/core/path";

// Build-time geometry in screen points. Offset the same curve with SVG
// strokes so the bezel stays 9 pt wide even through the corners.
export const screenPath = generatePath(402, 874, { radius: 56, smoothing: APPLE_SMOOTHING });

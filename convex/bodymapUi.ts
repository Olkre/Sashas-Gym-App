import { bodymapSvgPaths } from "./bodymapPaths";
import { bodymapBrowserBundle } from "./bodymapBrowserBundle";
import {
  canonicalMuscleIds,
  muscleDefinitions,
  prepareBodymaps,
  type BodymapConfiguration,
  type MuscleData,
} from "./bodymapModel";

/**
 * Visual bodymap UI for MCP clients (e.g. Claude).
 *
 * MCP Apps pattern (SEP-1865): a tool advertises
 * `_meta: { ui: { resourceUri: "ui://sgym/bodymap" } }` and the host fetches
 * the self-contained HTML below via `resources/read`. The HTML has no
 * external assets — inline SVG paths, inline CSS, and a tiny inline script —
 * so it renders inside a sandboxed iframe with no network access.
 *
 * Regression check: node ios-legacy/scripts/McpBodymapRegression.mjs.
 */

export const BODYMAP_APP_MIME = "text/html;profile=mcp-app";
export const BODYMAP_RESOURCE_URI = "ui://sgym/bodymap";
export const BODYMAP_EXERCISE_TEMPLATE =
  "ui://sgym/bodymap/exercise/{exerciseName}";
export const BODYMAP_FEMALE_RESOURCE_URI = "ui://sgym/bodymap/female";
export const BODYMAP_FEMALE_EXERCISE_TEMPLATE =
  "ui://sgym/bodymap/female/exercise/{exerciseName}";

export type BodymapGender = "male" | "female";

export const MUSCLE_MAP: Record<number, string> = Object.fromEntries(
  muscleDefinitions.map(([, label], index) => [index + 1, label]),
);

/** Compatibility for consumers using the original numeric SVG region IDs. */
export function resolveBodymapIds(name: string): number[] {
  return canonicalMuscleIds(name).map(
    (id) => muscleDefinitions.findIndex(([key]) => key === id) + 1,
  );
}

export type BodymapMuscleInput = {
  /** Muscle or category name, e.g. "Upper Chest" or "Chest". */
  name: string;
  /** 0–100 activation (exercise mode) or set count (volume mode). */
  value: number;
  /** Target sets (volume mode): color intensity = value/total. */
  total?: number;
};

export type BodymapRenderInput = {
  title: string;
  muscles: BodymapMuscleInput[];
  /** "activation" colors blue by %; "volume" colors green by sets. */
  mode?: "activation" | "volume";
  /** Body variant. Male is the standard; female is opt-in. */
  gender?: BodymapGender;
};
/** Escape labels used in server-rendered HTML. */
export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/** Escape embedded JSON so caller strings can never terminate an inline script. */
function scriptJson(value: unknown): string {
  return JSON.stringify(value)
    .replace(/</g, "\\u003c")
    .replace(/\u2028/g, "\\u2028")
    .replace(/\u2029/g, "\\u2029");
}

/** One cacheable, self-contained MCP App; configuration arrives via tool-result. */
export function renderBodymapAppHtml(
  config: BodymapConfiguration | null = null,
): string {
  // Embed a complete browser program. Serializing server-bundled functions
  // with toString() loses their injected (and possibly minified) helpers.
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>SGym Body map</title><style>
  :root{color-scheme:light dark;font-family:system-ui,sans-serif}
  *{box-sizing:border-box}body{margin:0;padding:8px;background:transparent}#maps{max-width:560px;margin:auto}svg{width:100%;max-height:560px;display:block}svg g[role=button]{cursor:pointer}svg g[data-muscle]{transition:opacity 180ms ease-out}svg g:focus{outline:none}svg[data-selection] g[data-muscle]:not(.selected):not(.hovered),svg[data-selection]>path,svg[data-hover] g[data-muscle]:not(.hovered),svg:not([data-selection]):has(g:focus-visible) g[data-muscle]:not(:focus-visible){opacity:.25}svg g.hovered,svg[data-selection] g.hovered{opacity:1}svg g:focus-visible{opacity:1}
  @media(prefers-reduced-motion:reduce){svg g[data-muscle]{transition:none}}
  </style></head><body><p id="status" role="status"></p><main id="maps"></main>
  <script>${bodymapBrowserBundle}\nSGymBodymap.bodymapApp(${scriptJson(config)},${scriptJson(bodymapSvgPaths)},${scriptJson(muscleDefinitions)},SGymBodymap.muscleColor);</script></body></html>`;
}

/** Backwards-compatible adapters use the same generic renderer. */
export function renderBodymapHtml(input: BodymapRenderInput): string {
  const rows = new Map<string, MuscleData>();
  for (const muscle of input.muscles) {
    for (const muscleId of canonicalMuscleIds(muscle.name)) {
      const current = rows.get(muscleId);
      if (!current || current.value < muscle.value)
        rows.set(muscleId, {
          muscleId,
          value: muscle.value,
          ...(muscle.total && muscle.total > 0
            ? { maxValue: muscle.total }
            : {}),
        });
    }
  }
  return renderBodymapAppHtml(
    prepareBodymaps({
      visualization: "single",
      maps: [
        {
          title: input.title,
          gender: input.gender ?? "male",
          data: [...rows.values()],
        },
      ],
      options: {
        mode: input.mode === "volume" ? "trainingVolume" : "activation",
        maxValue: input.mode === "volume" ? undefined : 100,
      },
    }),
  );
}

/** Map weekly-focus rows ({name, currentSets, targetSets}) to bodymap input. */
export function weeklyFocusToBodymapMuscles(
  items: Array<{ name: string; currentSets: number; targetSets: number }>,
): BodymapMuscleInput[] {
  return items.map((item) => ({
    name: item.name,
    value: item.currentSets,
    total: item.targetSets,
  }));
}

/** Map exercise-details muscles ({muscle, activationPercent}) to bodymap input. */
export function exerciseMusclesToBodymapInput(
  muscles: Array<{ muscle: string; activationPercent: number }>,
): BodymapMuscleInput[] {
  return muscles.map((muscle) => ({
    name: muscle.muscle,
    value: muscle.activationPercent,
  }));
}

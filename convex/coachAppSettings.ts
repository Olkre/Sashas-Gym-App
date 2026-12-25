// Fast Gym (iOS) and Web apply these changes locally after the user reviews them.
const settings = {
  weightUnit: { title: "Weight unit", values: ["lb", "kg"] },
  heightUnit: { title: "Height unit", values: ["in", "cm"] },
  language: { title: "Language", values: ["system", "english", "ukrainian"] },
  activityColor: { title: "Activity color preset", values: ["Default", "Blue", "Green", "Pink", "Barbie", "Purple"] },
  exercisePresentation: { title: "Open exercises as", values: ["sheet", "push", "fullScreen", "fade"] },
  liveActivities: { title: "Live Activities for workout progress on the Lock Screen and Dynamic Island", values: ["on", "off"] },
  restReminder: { title: "Rest timer notifications", values: ["on", "off"] },
  streakReminder: { title: "Streak reminder", values: ["on", "off"] },
  weeklyTargetReminder: { title: "Weekly target nudge", values: ["on", "off"] },
  darkAppearance: { title: "Dark appearance", values: ["on", "off"] },
  appearance: { title: "Theme: keep the app light or dark, or follow the device (system)", values: ["system", "light", "dark"] },
  gymCheckIn: { title: "Gym check-in button on the active workout (opens the gym app or an iPhone Shortcut; turning it on needs a saved link, which sgym_propose_gym_check_in_link can propose)", values: ["on", "off"] },
  bodyMapAnatomy: { title: "Body-map anatomy", values: ["male", "female"] },
  privateProfile: { title: "Private profile", values: ["on", "off"] },
  recentSearches: { title: "Recent searches: show previous search queries when opening search", values: ["on", "off"] },
  appIcon: { title: "App icon on the Home Screen (this iPhone only)", values: ["Default", "Blue", "Green", "Pink", "Barbie", "Purple"] },
  appleHealth: { title: "Apple Health: save completed workouts to Apple Health (turning it on asks for Health permission)", values: ["on", "off"] },
  aiFeatures: { title: "AI features: Coach, workout planning, and exercise generation on this device (turning it off also hides Coach)", values: ["on", "off"] },
} as const;

type Setting = keyof typeof settings;
const SETTING_ACTIONS = ["exportData", "importData", "healthHistory", "profilePhoto"] as const;
type SettingAction = typeof SETTING_ACTIONS[number];
type SettingChange = {
  setting: Setting | "weeklyTarget" | "trainingSetup" | "displayName" | "coachMemory" | "gymCheckInLink" | "settingAction";
  value: string;
  muscle?: string;
  updates?: Record<string, string>;
};

export const appSettingsInstructions = `You are SGym Coach inside Fast Gym's Profile settings. Respond briefly in the language used by the user. Use sgym_get_app_settings to check supported settings, training setup fields, display name, and current values. For an explicit, unambiguous request to make a supported change or open a setting control, call sgym_propose_app_setting (or sgym_propose_weekly_target for weekly muscle set goals, sgym_propose_training_setup for training goal/experience/days/equipment/favorites/body weight/height, sgym_propose_coach_memory to show/edit/add/remove Coach memory notes, sgym_propose_display_name for display name, sgym_propose_setting_action to start a Settings action such as exporting or importing data, saving past workouts to Apple Health, or choosing a profile photo, or sgym_propose_gym_check_in_link when the user gives the HTTPS link that opens their gym app or the name of an iPhone Shortcut for gym check-in). The app will show the user the exact proposed change and an Apply button. When the result is awaiting_user_confirmation, tell the user to review and apply it. When it is already_set, tell them the preference already has that value. Never say you applied a change. Propose at most one setting per request. If the request asks how or where, answer with the exact path from places in sgym_get_app_settings (for example Settings › Preferences › Weight unit) and call sgym_open_setting with that id when it is available. Read informal words generously: "kilos" means kg, "alerts" or "push" mean notifications, "accent" or a color name means Activity color, "dark mode", "light mode" or a light/dark "theme" means appearance (or darkAppearance), "check in", "gym pass" or "membership barcode" mean gymCheckIn; if the user wants check-in turned on and gymCheckInLink.saved is false, ask for their gym app link or Shortcut name instead of proposing gymCheckIn, "recent searches", "search history" or "previous queries" mean recentSearches, "log out" means Sign out, "backup" or "download my data" mean exportData, "app logo" means appIcon, "Health" or "HealthKit" mean appleHealth, "turn off AI" means aiFeatures. Coach can't sign out, delete the account, change sign-in methods, create or revoke MCP connections, unblock people, or switch the data environment: for those, point to the place (and call sgym_open_setting when available). If several changes are requested (outside a single training setup update), ask which to do first. If the setting, desired value or intent is unclear, ask a short question. If a change is unsupported, say that and give manual directions only if you know them. Stay within app settings.`;

/** The user's weight-unit preference from the app's settings snapshot, if the client sent one. */
export function preferredWeightUnit(context: string | undefined): "lb" | "kg" | undefined {
  try {
    const parsed = JSON.parse(context ?? "{}");
    const nested = parsed?.appSettings;
    const current = nested && typeof nested === "object" && !Array.isArray(nested) ? nested : parsed;
    const unit = current?.weightUnit;
    return unit === "lb" || unit === "kg" ? unit : undefined;
  } catch { return undefined; }
}

export function appSettingsTools(context: string | undefined) {
  let snapshot: unknown;
  try { snapshot = JSON.parse(context ?? "{}"); }
  catch { snapshot = {}; }
  const parsedObj = snapshot && typeof snapshot === "object" && !Array.isArray(snapshot)
    ? snapshot as Record<string, unknown> : {};
  const nested = parsedObj.appSettings;
  const current = nested && typeof nested === "object" && !Array.isArray(nested)
    ? nested as Record<string, unknown>
    : parsedObj;
  const hasSnapshotKeys = Object.keys(current).length > 0;
  const catalog = Object.entries(settings)
    .filter(([id]) => !hasSnapshotKeys || Object.prototype.hasOwnProperty.call(current, id))
    .map(([id, { title, values }]) => {
      const value = current[id];
      return { id, title, values, current: typeof value === "string" && values.some(allowed => allowed === value) ? value : null };
    });
  const trainingSetup = current.trainingSetup && typeof current.trainingSetup === "object" && !Array.isArray(current.trainingSetup)
    ? current.trainingSetup as Record<string, string>
    : null;
  const displayName = typeof current.displayName === "string" ? current.displayName : null;
  // Only clients that can save a check-in link from Coach send this ("saved" or "none"); the link itself stays on the device.
  const actionIds = Array.isArray(current.settingActions)
    ? current.settingActions.filter((id): id is string => typeof id === "string" && SETTING_ACTIONS.includes(id as SettingAction))
    : [];
  const checkInLinkState = current.gymCheckInLink === "saved" || current.gymCheckInLink === "none" ? current.gymCheckInLink : null;
  const places = settingsPlaces(parsedObj.settingsRegistry);
  let proposed: SettingChange | undefined;
  let opened: string | undefined;
  const handlers = {
    sgym_get_app_settings: async () => ({
      preferences: catalog,
      ...(trainingSetup ? { trainingSetup } : {}),
      ...(displayName !== null ? { displayName } : {}),
      ...(checkInLinkState ? { gymCheckInLink: { saved: checkInLinkState === "saved" } } : {}),
      ...(actionIds.length ? { actions: actionIds } : {}),
      ...(places.length ? { places } : {}),
    }),
    sgym_open_setting: async (input: Record<string, unknown>) => {
      const place = places.find(entry => entry.id === input.id);
      if (!place) throw new Error("Unknown setting. Use an id from places in sgym_get_app_settings.");
      opened = place.id;
      return { status: "shown", location: place.location };
    },
    sgym_propose_app_setting: async (input: Record<string, unknown>) => {
      const { setting, value } = input;
      const target = catalog.find(entry => entry.id === setting);
      if (!target || typeof value !== "string" || !target.values.some(allowed => allowed === value)) {
        throw new Error("Unsupported setting or value. Use sgym_get_app_settings to check supported values.");
      }
      if (proposed && (proposed.setting !== setting || proposed.value !== value)) {
        throw new Error("Only one change can be proposed per request.");
      }
      if (target.current === value) return { status: "already_set" };
      proposed = { setting: target.id as Setting, value };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_weekly_target: async (input: Record<string, unknown>) => {
      const muscle = typeof input.muscle === "string" ? input.muscle.trim() : "";
      const targetSets = typeof input.targetSets === "number" ? Math.round(input.targetSets) : NaN;
      if (!muscle || !Number.isFinite(targetSets) || targetSets < 0 || targetSets > 40) {
        throw new Error("Provide a muscle group name and a weekly target between 0 and 40 sets.");
      }
      proposed = { setting: "weeklyTarget", value: String(targetSets), muscle };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_training_setup: async (input: Record<string, unknown>) => {
      const allowedKeys = ["goal", "experience", "days", "equipment", "favorites", "weightLb", "heightCm"] as const;
      const updates: Record<string, string> = {};
      for (const key of allowedKeys) {
        const raw = input[key];
        if (typeof raw === "string" && raw.trim()) updates[key] = raw.trim().slice(0, 240);
        else if (typeof raw === "number" && Number.isFinite(raw)) updates[key] = String(raw);
      }
      if (Object.keys(updates).length === 0) {
        throw new Error("Provide at least one training setup field to update.");
      }
      proposed = { setting: "trainingSetup", value: JSON.stringify(updates), updates };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_display_name: async (input: Record<string, unknown>) => {
      const name = typeof input.name === "string" ? input.name.trim() : "";
      if (!name || name.length > 80) {
        throw new Error("Provide a display name between 1 and 80 characters.");
      }
      if (displayName === name) return { status: "already_set" };
      proposed = { setting: "displayName", value: name };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_gym_check_in_link: async (input: Record<string, unknown>) => {
      if (!checkInLinkState) throw new Error("This app can't save a gym check-in link from Coach.");
      const value = gymCheckInLinkValue(input);
      if (!value) {
        throw new Error("Provide either an HTTPS link that opens the gym's iPhone app (no username or password in it) or the exact name of an iPhone Shortcut.");
      }
      if (proposed && (proposed.setting !== "gymCheckInLink" || proposed.value !== value)) {
        throw new Error("Only one change can be proposed per request.");
      }
      proposed = { setting: "gymCheckInLink", value };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_setting_action: async (input: Record<string, unknown>) => {
      const action = input.action;
      if (typeof action !== "string" || !actionIds.includes(action)) {
        throw new Error(`Unsupported action. Use one of: ${actionIds.join(", ")}.`);
      }
      if (proposed && (proposed.setting !== "settingAction" || proposed.value !== action)) {
        throw new Error("Only one change can be proposed per request.");
      }
      proposed = { setting: "settingAction", value: action };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
    sgym_propose_coach_memory: async (input: Record<string, unknown>) => {
      const updates: Record<string, string> = {};
      if (typeof input.kind === "string" && input.kind.trim()) updates.kind = input.kind.trim();
      if (typeof input.text === "string" && input.text.trim()) updates.text = input.text.trim().slice(0, 240);
      proposed = {
        setting: "coachMemory",
        value: updates.text ? updates.text : "open",
        ...(Object.keys(updates).length ? { updates } : {}),
      };
      return { status: "awaiting_user_confirmation", ...proposed };
    },
  };
  return {
    tools: [
      { type: "function" as const, function: {
        name: "sgym_get_app_settings",
        description: "List the supported app preferences, training setup fields (goal, experience, days, equipment, favorites, weightLb, heightCm), display name, and their current values.",
        parameters: { type: "object", properties: {}, additionalProperties: false },
      } },
      { type: "function" as const, function: {
        name: "sgym_propose_app_setting",
        description: "Propose one change explicitly requested by the user. The app changes the setting only if the user taps Apply.",
        parameters: {
          type: "object",
          properties: {
            setting: { type: "string", enum: Object.keys(settings) },
            value: { type: "string", maxLength: 32 },
          },
          required: ["setting", "value"],
          additionalProperties: false,
        },
      } },
      { type: "function" as const, function: {
        name: "sgym_propose_weekly_target",
        description: "Propose changing a muscle group's weekly set target (0-40 sets). The app applies it only when the user clicks Apply.",
        parameters: {
          type: "object",
          properties: {
            muscle: { type: "string", maxLength: 64 },
            targetSets: { type: "number", minimum: 0, maximum: 40 },
          },
          required: ["muscle", "targetSets"],
          additionalProperties: false,
        },
      } },
      { type: "function" as const, function: {
        name: "sgym_propose_training_setup",
        description: "Propose updating one or more Training setup fields (goal, experience, days, equipment, favorites, weightLb, heightCm). The app applies them only when the user clicks Apply.",
        parameters: {
          type: "object",
          properties: {
            goal: { type: "string", maxLength: 240 },
            experience: { type: "string", maxLength: 80 },
            days: { type: "string", maxLength: 16 },
            equipment: { type: "string", maxLength: 240 },
            favorites: { type: "string", maxLength: 240 },
            weightLb: { type: "string", maxLength: 32 },
            heightCm: { type: "string", maxLength: 32 },
          },
          additionalProperties: false,
        },
      } },
      { type: "function" as const, function: {
        name: "sgym_propose_display_name",
        description: "Propose updating the user's profile display name. The app applies it only when the user clicks Apply.",
        parameters: {
          type: "object",
          properties: {
            name: { type: "string", maxLength: 80 },
          },
          required: ["name"],
          additionalProperties: false,
        },
      } },
      ...(actionIds.length ? [{ type: "function" as const, function: {
        name: "sgym_propose_setting_action",
        description: "Show a card with a button that starts one Settings action when the user taps it: exportData (share a CSV/JSON export of all workouts), importData (import workouts from CSV, JSON, or pasted notes), healthHistory (save existing workouts to Apple Health), profilePhoto (choose a new profile photo). The user finishes it in the app.",
        parameters: {
          type: "object",
          properties: { action: { type: "string", enum: actionIds } },
          required: ["action"],
          additionalProperties: false,
        },
      } }] : []),
      ...(checkInLinkState ? [{ type: "function" as const, function: {
        name: "sgym_propose_gym_check_in_link",
        description: "Propose saving the gym check-in link the user gave: an HTTPS link that opens their gym's iPhone app, or the name of an iPhone Shortcut that opens it. Give exactly one of link or shortcut, copied from the user's message; never guess a link. Saving the first link also turns on the check-in button. The app saves it only when the user taps Save.",
        parameters: {
          type: "object",
          properties: {
            link: { type: "string", maxLength: 2048 },
            shortcut: { type: "string", maxLength: 120 },
          },
          additionalProperties: false,
        },
      } }] : []),
      { type: "function" as const, function: {
        name: "sgym_propose_coach_memory",
        description: "Show the interactive Coach memory control card in chat so the user can view, add, edit, or delete Coach memory notes.",
        parameters: {
          type: "object",
          properties: {
            kind: { type: "string", enum: ["reason", "preference", "constraint"] },
            text: { type: "string", maxLength: 240 },
          },
          additionalProperties: false,
        },
      } },
      ...(places.length ? [{ type: "function" as const, function: {
        name: "sgym_open_setting",
        description: "Show the user an Open button for one setting or page from places, for where/how questions or anything Coach can't change itself (for example Apple Health, export, sign-in options, delete account).",
        parameters: {
          type: "object",
          properties: { id: { type: "string", enum: places.map(place => place.id) } },
          required: ["id"],
          additionalProperties: false,
        },
      } }] : []),
    ],
    handlers,
    proposedChange: () => proposed,
    openedSetting: () => opened,
  };
}

/**
 * The link the app would store for a proposed check-in, in the same shapes Fast Gym's Gym check-in
 * screen accepts: an HTTPS app link without credentials, or a shortcuts://run-shortcut URL for a
 * Shortcut name. Undefined when the input is neither (or both).
 */
export function gymCheckInLinkValue(input: Record<string, unknown>): string | undefined {
  const link = typeof input.link === "string" ? input.link.trim() : "";
  const shortcut = typeof input.shortcut === "string" ? input.shortcut.trim() : "";
  if (link && shortcut) return undefined;
  if (shortcut) {
    if (shortcut.length > 120 || /[\u0000-\u001f]/.test(shortcut)) return undefined;
    return `shortcuts://run-shortcut?name=${encodeURIComponent(shortcut)}`;
  }
  if (!link || link.length > 2048) return undefined;
  let url: URL;
  try { url = new URL(link); } catch { return undefined; }
  if (url.protocol !== "https:" || !url.hostname || url.username || url.password) return undefined;
  return url.href;
}

type SettingsPlace = { id: string; title: string; location: string; type: string; summary?: string };

/** The client's settings registry (iOS SettingsRegistry.json): where every row lives and what kind of control it is. */
export function settingsPlaces(raw: unknown): SettingsPlace[] {
  if (!Array.isArray(raw)) return [];
  const text = (value: unknown, max: number) => typeof value === "string" && value.trim() ? value.trim().slice(0, max) : undefined;
  const places: SettingsPlace[] = [];
  for (const item of raw.slice(0, 120)) {
    if (!item || typeof item !== "object") continue;
    const entry = item as Record<string, unknown>;
    const id = text(entry.id, 64);
    const title = text(entry.title, 80);
    const location = text(entry.location, 160);
    const type = text(entry.type, 16);
    if (!id || !/^[A-Za-z0-9.]+$/.test(id) || !title || !location || !type || places.some(place => place.id === id)) continue;
    const summary = text(entry.summary, 160);
    places.push({ id, title, location, type, ...(summary ? { summary } : {}) });
  }
  return places;
}

type JevRow = {
  id: string;
  title: string;
  section: string;
  criterion: string;
  coachSetting?: string;
  values: Array<{ value: string; criterion: string }>;
};
type JevAnswer = { choice?: string; probabilities?: Record<string, number> };
type JevQuestion = { type: "choice"; instructions: string; criteria: Record<string, string> };

const JEV_NONE = "none";
const JEV_ACCEPT = 0.5;
const JEV_RUNNER_UP_MARGIN = 0.35;
const JEV_MAX_MESSAGE = 500;
const JEV_TOGGLE_WORDS: Record<string, string> = {
  on: "on: turn it on, enable, show, connect, start, allow",
  off: "off: turn it off, disable, hide, stop, mute, no more",
};
const JEV_SKIPPED_PATH = new Set(["Settings", "Labs", "Form check", "Search"]);

const jevKey = (id: string) => id.replace(/[^a-zA-Z0-9]+/g, "_");

/** Registry rows the client sent, grouped the way Settings shows them (Preferences, Notifications…). */
function jevRows(raw: unknown): JevRow[] {
  if (!Array.isArray(raw)) return [];
  const text = (value: unknown, max: number) => typeof value === "string" && value.trim() ? value.trim().slice(0, max) : undefined;
  const rows: JevRow[] = [];
  for (const item of raw.slice(0, 120)) {
    if (!item || typeof item !== "object") continue;
    const entry = item as Record<string, unknown>;
    const id = text(entry.id, 64);
    const title = text(entry.title, 80);
    const location = text(entry.location, 160);
    if (!id || !/^[A-Za-z0-9.]+$/.test(id) || !title || !location || rows.some(row => row.id === id)) continue;
    const path = location.split(" › ").slice(0, -1);
    const section = path.filter(part => !JEV_SKIPPED_PATH.has(part)).at(-1) ?? path[0] ?? "Profile";
    const summary = text(entry.summary, 160);
    const keywords = text(entry.keywords, 400);
    const coachSetting = text(entry.coachSetting, 64);
    const words = entry.valueWords && typeof entry.valueWords === "object" ? entry.valueWords as Record<string, unknown> : {};
    const values = (Array.isArray(entry.values) ? entry.values : [])
      .map(value => text(value, 32))
      .filter((value): value is string => !!value)
      .slice(0, 12)
      .map(value => {
        const synonyms = text(words[value], 200);
        const toggle = entry.type === "toggle" ? JEV_TOGGLE_WORDS[value] : undefined;
        return { value, criterion: toggle ?? [value, synonyms].filter(Boolean).join(", ") };
      });
    rows.push({
      id, title, section,
      criterion: [location, summary, keywords && `words: ${keywords}`].filter(Boolean).join(". "),
      ...(coachSetting ? { coachSetting } : {}),
      values,
    });
  }
  return rows;
}

type JevEndpoint = { url: string; apiKey: string; model: string };

/** TypeSafe directly when TYPESAFE_API_KEY is set, else Jev through the OpenRouter key Coach already uses. */
function jevEndpoint(): JevEndpoint | undefined {
  const typesafeKey = process.env.TYPESAFE_API_KEY?.trim();
  const model = process.env.TYPESAFE_MODEL?.trim();
  if (typesafeKey) {
    const base = (process.env.TYPESAFE_BASE_URL?.trim() || "https://api.typesafe.ai").replace(/\/+$/, "");
    return { url: `${base}/v1/systemone`, apiKey: typesafeKey, model: model || "jev-latest" };
  }
  const openRouterKey = process.env.OPENROUTER_API_KEY?.trim();
  return openRouterKey
    ? { url: "https://openrouter.ai/api/v1/systemone", apiKey: openRouterKey, model: model || "typesafe/jev-1.13" }
    : undefined;
}

async function askJev(endpoint: JevEndpoint, state: Record<string, string>, questions: Record<string, JevQuestion>) {
  const response = await fetch(endpoint.url, {
    method: "POST",
    headers: { Authorization: `Bearer ${endpoint.apiKey}`, "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ model: endpoint.model, state, questions }),
    signal: AbortSignal.timeout(4000),
  });
  if (!response.ok) throw new Error(`Jev returned ${response.status}`);
  const payload = await response.json() as { answers?: Record<string, JevAnswer> };
  return payload.answers ?? {};
}

const rankedChoices = (answer: JevAnswer | undefined) => Object.entries(answer?.probabilities ?? {})
  .filter(([key]) => key !== JEV_NONE)
  .sort((a, b) => b[1] - a[1]);

/**
 * Ask Jev, in two rounds, which section, row and value a settings question means: round 1 picks
 * the section and whether the user wants a change; round 2 picks the row among that section's rows
 * (and the runner-up section's when Jev was close) plus a value for every row Coach may change.
 * A confident pick goes through the same handlers the model uses, so it yields the same Apply card
 * or Open button. Undefined when Jev isn't configured, unsure, or fails; the caller then asks the
 * model. Never throws.
 */
export async function jevSettingsAnswer(message: string, context: string | undefined, settings: ReturnType<typeof appSettingsTools>) {
  const endpoint = jevEndpoint();
  const question = message.trim();
  if (!endpoint || !question || question.length > JEV_MAX_MESSAGE) return undefined;
  let registry: unknown;
  try { registry = JSON.parse(context ?? "{}")?.settingsRegistry; } catch { return undefined; }
  const rows = jevRows(registry);
  if (!rows.length) return undefined;
  const sections = new Map<string, JevRow[]>();
  for (const row of rows) sections.set(row.section, [...(sections.get(row.section) ?? []), row]);
  const sectionByKey = new Map([...sections.keys()].map(name => [jevKey(name), name]));
  const state = { app: "SGym, a workout tracking app", screen: "Profile & Settings search", user_message: question };
  const started = Date.now();
  try {
    const sectionCriteria: Record<string, string> = {};
    for (const [name, sectionRows] of sections) sectionCriteria[jevKey(name)] = `${name}: ${sectionRows.map(row => row.title).join(", ")}`;
    sectionCriteria[JEV_NONE] = "Not about the app's profile or settings";
    const one = await askJev(endpoint, state, {
      category: { type: "choice", instructions: "Which section of the app's Profile & Settings is the user asking about?", criteria: sectionCriteria },
      intent: { type: "choice", instructions: "What does the user want to do with that setting?", criteria: {
        change: "Change it to a specific value, or turn it on or off",
        find: "Find it, open it, or ask where or how it works, without naming a new value",
      } },
    });
    if (one.category?.choice === JEV_NONE) return undefined;
    const [first, second] = rankedChoices(one.category);
    if (!first) return undefined;
    const picked = [first, ...(second && first[1] - second[1] < JEV_RUNNER_UP_MARGIN ? [second] : [])]
      .map(([key]) => sectionByKey.get(key))
      .filter((name): name is string => !!name);
    const pool = picked.flatMap(name => sections.get(name) ?? []);
    const rowCriteria: Record<string, string> = {};
    for (const row of pool) rowCriteria[jevKey(row.id)] = row.criterion;
    rowCriteria[JEV_NONE] = "None of these settings";
    const questions: Record<string, JevQuestion> = {
      setting: { type: "choice", instructions: "Which setting is the user asking about?", criteria: rowCriteria },
    };
    for (const row of pool) {
      if (!row.coachSetting || !row.values.length) continue;
      const criteria: Record<string, string> = {};
      for (const value of row.values) criteria[jevKey(value.value)] = value.criterion;
      criteria[JEV_NONE] = "The user doesn't name a value";
      questions[`value__${jevKey(row.id)}`] = { type: "choice", instructions: `If the user wants to change "${row.title}", which value do they want?`, criteria };
    }
    const two = await askJev(endpoint, state, questions);
    const rowKey = two.setting?.choice;
    const row = rowKey && rowKey !== JEV_NONE ? pool.find(entry => jevKey(entry.id) === rowKey) : undefined;
    if (!row) return undefined;
    const sectionP = picked.reduce((sum, name) => sum + (one.category?.probabilities?.[jevKey(name)] ?? 0), 0);
    const confidence = sectionP * (two.setting?.probabilities?.[rowKey!] ?? 0);
    if (confidence < JEV_ACCEPT) return undefined;
    const valueKey = two[`value__${jevKey(row.id)}`]?.choice;
    const value = one.intent?.choice === "change" ? row.values.find(entry => jevKey(entry.value) === valueKey)?.value : undefined;
    let status: unknown;
    if (row.coachSetting && value) {
      status = await settings.handlers.sgym_propose_app_setting({ setting: row.coachSetting, value }).catch(() => undefined);
    }
    const settingChange = settings.proposedChange();
    if (!settingChange) await settings.handlers.sgym_open_setting({ id: row.id }).catch(() => undefined);
    const openSetting = settingChange ? undefined : settings.openedSetting();
    if (!settingChange && !openSetting) return undefined;
    const pick = { section: picked.join(" + "), setting: row.id, intent: one.intent?.choice, ...(value ? { value } : {}), confidence: Math.round(confidence * 100) / 100 };
    return {
      ...(settingChange ? { settingChange } : {}),
      ...(openSetting ? { openSetting } : {}),
      trace: {
        tool: "jev_settings_lookup",
        query: question,
        returned: JSON.stringify({ ...pick, ...(status ? { status } : {}) }),
        ms: Date.now() - started,
        selectedBy: "jev" as const,
      },
    };
  } catch (error) {
    console.warn("Jev settings lookup failed; asking the model", error);
    return undefined;
  }
}

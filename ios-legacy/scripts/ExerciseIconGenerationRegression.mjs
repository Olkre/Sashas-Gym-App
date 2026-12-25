import { PNG } from "pngjs";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";
import { getFunctionName } from "convex/server";
import { ConvexError } from "convex/values";

// Run production job handlers and the OpenRouter request against deterministic fixtures.
const temp = await fs.mkdtemp(path.join(process.cwd(), "node_modules/.exercise-icon-test-"));
const oldKey = process.env.OPENROUTER_API_KEY;
const oldFetch = globalThis.fetch;
const oldLegacy = process.env.openrouter;
try {
  process.env.OPENROUTER_API_KEY = "fixture-only";
  await build({ entryPoints: ["convex/exerciseIcons.ts", "convex/exerciseIconGeneration.ts", "convex/exercises.ts", "convex/lib/exerciseIconMask.ts"], outdir: temp, bundle: true, packages: "external", platform: "node", format: "esm", logLevel: "silent" });
  const jobs = await import(pathToFileURL(path.join(temp, "exerciseIcons.js")));
  const { generate } = await import(pathToFileURL(path.join(temp, "exerciseIconGeneration.js")));
  const { exerciseIconMask } = await import(pathToFileURL(path.join(temp, "lib/exerciseIconMask.js")));
  const { updateExercise, createExercise } = await import(pathToFileURL(path.join(temp, "exercises.js")));
  const docs = new Map([
    ["exercise", { _id: "exercise", name: "Hammer curl", description: "Curl dumbbells with palms facing inward", exerciseType: "dumbbell", icon: "ExerciseIcons/hammercurl", isArchived: false }],
    ["owner", { _id: "owner" }],
    ["stranger", { _id: "stranger" }],
  ]);
  let caller = "owner";
  const deleted = [];
  const scheduled = [];
  let stored = 0;
  const ctx = {
    auth: { getUserIdentity: async () => caller ? { subject: `${caller}|session` } : null },
    db: {
      get: async id => docs.get(id) ?? null,
      normalizeId: (table, id) => id.startsWith("job-") ? id : null,
      patch: async (id, changes) => docs.set(id, { ...docs.get(id), ...changes }),
      insert: async (table, value) => { const id = `job-${docs.size}`; docs.set(id, { ...value, _id: id, _creationTime: Date.now(), table }); return id; },
      delete: async id => docs.delete(id),
      query: table => {
        let predicates = [];
        const chain = {
          withIndex: (_, filter) => {
            const q = { eq: (key, value) => { predicates.push(row => row[key] === value); return q; },
              gte: (key, value) => { predicates.push(row => row[key] >= value); return q; } };
            filter(q); return chain;
          },
          rows: () => [...docs.values()].filter(row => (row.table === table || (table === "exercises" && row._id === "exercise")) && predicates.every(p => p(row))),
          order: () => chain,
          first: async () => chain.rows()[0] ?? null,
          take: async n => chain.rows().slice(0, n),
          collect: async () => chain.rows(),
        };
        return chain;
      },
    },
    scheduler: { runAfter: async (delay, fn, args) => scheduled.push({ delay, fn: getFunctionName(fn), args }) },
    storage: { store: async blob => { assert.equal(blob.type, "image/png"); stored++; return `storage-${stored}`; }, delete: async id => deleted.push(id), getUrl: async id => `https://storage.test/${id}` },
    runMutation: async (fn, args) => jobs[getFunctionName(fn).split(":")[1]]._handler(ctx, args),
  };
  // Timing includes acknowledged jobs but never another user's history or failed runs.
  const timingFixtures = [
    { _id: "timing-1", table: "exerciseIconJobs", userId: "owner", status: "succeeded", createdAt: 1000, completedAt: 11000, acknowledged: true },
    { _id: "timing-2", table: "exerciseIconJobs", userId: "owner", status: "succeeded", createdAt: 1000, completedAt: 21000, acknowledged: true },
    { _id: "timing-3", table: "exerciseIconJobs", userId: "owner", status: "succeeded", createdAt: 1000, completedAt: 91000, acknowledged: false },
    { _id: "timing-failed", table: "exerciseIconJobs", userId: "owner", status: "failed", createdAt: 1000, completedAt: 999000 },
    { _id: "timing-other", table: "exerciseIconJobs", userId: "stranger", status: "succeeded", createdAt: 1000, completedAt: 999000 },
  ];
  timingFixtures.forEach(job => docs.set(job._id, job));
  assert.deepEqual(await jobs.generationTiming._handler(ctx, {}), { sampleCount: 3, medianDurationMs: 20000 });
  caller = null;
  assert.deepEqual(await jobs.generationTiming._handler(ctx, {}), { sampleCount: 0, medianDurationMs: null });
  caller = "owner";
  timingFixtures.forEach(job => docs.delete(job._id));
  caller = null;
  await assert.rejects(() => jobs.start._handler(ctx, { exerciseId: "exercise" }), /Unauthorized/);
  assert.deepEqual(await jobs.list._handler(ctx, {}), []);
  caller = "owner";
  delete process.env.OPENROUTER_API_KEY;
  delete process.env.openrouter;
  await assert.rejects(() => jobs.start._handler(ctx, { exerciseId: "exercise" }), /configured/);
  process.env.OPENROUTER_API_KEY = "fixture-only";
  const id = await jobs.start._handler(ctx, { exerciseId: "exercise" });
  assert.equal(await jobs.start._handler(ctx, { exerciseId: "exercise" }), id, "retry reuses queued job");
  assert.equal(docs.get(id).description, "Curl dumbbells with palms facing inward");
  assert.equal(scheduled.length, 2, "durably enqueue generation and timeout");
  assert.equal((await jobs.list._handler(ctx, {})).length, 1);
  caller = "stranger";
  assert.deepEqual(await jobs.list._handler(ctx, {}), []);
  await assert.rejects(() => jobs.acknowledge._handler(ctx, { jobId: id }), /Job not found/);
  await assert.rejects(() => jobs.start._handler(ctx, { exerciseId: "exercise" }), /already/);
  caller = "owner";
  let requests = 0;
  const source = new PNG({ width: 32, height: 32 });
  source.data.fill(255);
  for (let y = 8; y < 24; y++) for (let x = 8; x < 24; x++) {
    const offset = (y * 32 + x) * 4;
    source.data[offset] = source.data[offset + 1] = source.data[offset + 2] = 0;
  }
  const png = PNG.sync.write(source);
  const mask = PNG.sync.read(exerciseIconMask(png));
  assert.equal(mask.data[3], 0, "opaque white matte becomes transparent");
  assert.equal(mask.data[(Math.floor(mask.height / 2) * mask.width + Math.floor(mask.width / 2)) * 4 + 3], 255, "black silhouette stays visible");
  assert.throws(() => exerciseIconMask(Buffer.from("not a PNG")), /Invalid image/);
  const blank = new PNG({ width: 32, height: 32 }); blank.data.fill(255);
  assert.throws(() => exerciseIconMask(PNG.sync.write(blank)), /usable silhouette/);
  function visibleBounds(image) {
    let minX = image.width, minY = image.height, maxX = -1, maxY = -1;
    for (let y = 0; y < image.height; y++) for (let x = 0; x < image.width; x++) {
      if (image.data[(y * image.width + x) * 4 + 3] <= 16) continue;
      minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
    }
    return { width: maxX - minX + 1, height: maxY - minY + 1, centerX: (maxX + minX + 1) / 2, centerY: (maxY + minY + 1) / 2 };
  }
  for (const [width, height, x, y, bodyWidth, bodyHeight] of [[128, 128, 16, 50, 12, 48], [256, 128, 70, 20, 96, 24]]) {
    const padded = new PNG({ width, height }); padded.data.fill(255);
    for (let sy = y; sy < y + bodyHeight; sy++) for (let sx = x; sx < x + bodyWidth; sx++) {
      const index = (sy * width + sx) * 4;
      padded.data[index] = padded.data[index + 1] = padded.data[index + 2] = 0;
    }
    const normalized = PNG.sync.read(exerciseIconMask(PNG.sync.write(padded)));
    const bounds = visibleBounds(normalized);
    assert.equal(normalized.width, 512); assert.equal(normalized.height, 512);
    assert.ok(Math.abs(Math.max(bounds.width, bounds.height) / 512 - 0.95) < 0.01, 'Excess matte must not shrink the visible artwork');
    assert.ok(Math.abs(bounds.width / bounds.height - bodyWidth / bodyHeight) < 0.02, 'Preserve the pose and equipment aspect ratio');
    assert.ok(Math.abs(bounds.centerX - 256) <= 1 && Math.abs(bounds.centerY - 256) <= 1, 'Center off-axis artwork');
    const again = visibleBounds(PNG.sync.read(exerciseIconMask(PNG.sync.write(normalized))));
    assert.ok(Math.abs(again.width - bounds.width) <= 2 && Math.abs(again.height - bounds.height) <= 2, 'Repeated processing must not keep enlarging the icon');
  }
  globalThis.fetch = async (url, init) => {
    requests++;
    assert.equal(String(url), "https://openrouter.ai/api/v1/images");
    assert.equal(init.headers.Authorization, "Bearer fixture-only");
    const body = JSON.parse(init.body);
    assert.equal(body.background, "opaque");
    assert.equal(body.input_references.length, 3, "sends actual reference images, not just a style prompt");
    for (const reference of body.input_references) assert.ok(reference.image_url.url.startsWith("data:image/png;base64,"));
    assert.match(body.prompt, /Hammer curl/);
    assert.match(body.prompt, /Curl dumbbells with palms facing inward/);
    assert.match(body.prompt, /description as the primary source/);
    return Response.json({ data: [{ b64_json: png.toString("base64") }] });
  };
  await generate._handler(ctx, { jobId: id });
  assert.equal(requests, 1);
  assert.equal(docs.get("exercise").icon, `generated:${id}`);
  assert.equal(docs.get(id).status, "succeeded");
  await generate._handler(ctx, { jobId: id });
  assert.equal(requests, 1, "a completed job never makes another billed request");
  await jobs.expire._handler(ctx, { jobId: id });
  assert.equal(docs.get(id).status, "succeeded");
  assert.equal(await jobs.publishedImage._handler(ctx, { id: "invalid" }), null);
  assert.equal(await jobs.publishedImage._handler(ctx, { id }), "https://storage.test/storage-1");
  await jobs.acknowledge._handler(ctx, { jobId: id });
  assert.deepEqual(await jobs.list._handler(ctx, {}), []);

  // Saving metadata from a stale sheet preserves a completed icon.
  await updateExercise._handler(ctx, { exerciseId: "exercise", name: "Hammer curl", exerciseType: "dumbbell", preserveIcon: true, icon: "old-snapshot" });
  assert.equal(docs.get("exercise").icon, `generated:${id}`);
  const stale = await jobs.start._handler(ctx, { exerciseId: "exercise" });
  await jobs.claim._handler(ctx, { jobId: stale });
  await ctx.db.patch("exercise", { icon: "figure.run" });
  await jobs.finish._handler(ctx, { jobId: stale, storageId: "orphan" });
  assert.equal(docs.get(stale).status, "superseded");
  assert.equal(docs.get("exercise").icon, "figure.run");
  assert.ok(deleted.includes("orphan"));
  assert.equal(await jobs.publishedImage._handler(ctx, { id: stale }), null);

  // Even explicitly reselecting the same icon while work runs must win.
  docs.set("job-same", { ...docs.get(id), _id: "job-same", status: "generating", storageId: undefined,
    baseIcon: "figure.run", baseIconRevision: docs.get("exercise").iconRevision ?? 0, createdAt: Date.now() - 172_800_000 });
  await updateExercise._handler(ctx, { exerciseId: "exercise", name: "Hammer curl", exerciseType: "dumbbell", icon: "figure.run" });
  await jobs.finish._handler(ctx, { jobId: "job-same", storageId: "same-icon-orphan" });
  assert.equal(docs.get("job-same").status, "superseded");
  assert.ok(deleted.includes("same-icon-orphan"));

  const timeout = await jobs.start._handler(ctx, { exerciseId: "exercise" });
  await jobs.claim._handler(ctx, { jobId: timeout });
  await jobs.expire._handler(ctx, { jobId: timeout });
  await jobs.finish._handler(ctx, { jobId: timeout, storageId: "late" });
  assert.equal(docs.get(timeout).status, "failed");
  assert.ok(deleted.includes("late"));
  const failed = await jobs.start._handler(ctx, { exerciseId: "exercise" });
  globalThis.fetch = async () => new Response("upstream failure", { status: 500 });
  await generate._handler(ctx, { jobId: failed });
  assert.equal(docs.get(failed).status, "failed");
  assert.equal(docs.get("exercise").icon, "figure.run");
  assert.doesNotMatch(docs.get(failed).error, /upstream|fixture-only/);
  await jobs.start._handler(ctx, { exerciseId: "exercise" });
  await jobs.expire._handler(ctx, { jobId: [...docs.values()].at(-1)._id });
  await jobs.start._handler(ctx, { exerciseId: "exercise" });
  await jobs.expire._handler(ctx, { jobId: [...docs.values()].at(-1)._id });
  await assert.rejects(() => jobs.start._handler(ctx, { exerciseId: "exercise" }), error => error instanceof ConvexError && error.data === "You can generate up to 6 exercise icons per day. Try again tomorrow.");
  // Drafts share the same quota, ownership checks, and durable generator.
  await assert.rejects(() => jobs.startDraft._handler(ctx, { name: "New movement", exerciseType: "activity" }), /6 exercise icons/);
  for (const [key, row] of docs) if (row.table === "exerciseIconJobs") docs.delete(key);
  caller = null;
  await assert.rejects(() => jobs.startDraft._handler(ctx, { name: "New movement", exerciseType: "activity" }), /Unauthorized/);
  caller = "owner";
  const draft = await jobs.startDraft._handler(ctx, { name: "New movement", exerciseType: "activity", description: "  Step sideways over a box  " });
  assert.equal(docs.get(draft).description, "Step sideways over a box");
  await assert.rejects(() => jobs.startDraft._handler(ctx, { name: "New movement", exerciseType: "activity", description: "Different movement" }), /wait/);
  assert.equal(docs.get(draft).exerciseId, undefined);
  assert.equal(await jobs.startDraft._handler(ctx, { name: "New movement", exerciseType: "activity", description: "Step sideways over a box" }), draft);
  caller = "stranger";
  assert.equal(await jobs.draftState._handler(ctx, { jobId: draft }), null);
  caller = "owner";
  await jobs.claim._handler(ctx, { jobId: draft });
  await jobs.finish._handler(ctx, { jobId: draft, storageId: "draft-image" });
  assert.equal((await jobs.draftState._handler(ctx, { jobId: draft })).icon, `generated:${draft}`);
  assert.equal(docs.get("exercise").icon, "figure.run", "An unsaved draft must not alter a catalog exercise");
  await jobs.cleanupDraft._handler(ctx, { jobId: draft });
  assert.ok(deleted.includes("draft-image"));
  assert.equal(docs.has(draft), false);
  const edited = await jobs.start._handler(ctx, { exerciseId: "exercise", description: "  Press overhead  " });
  assert.equal(docs.get(edited).description, "Press overhead", "The current editor description overrides the saved one");
  await assert.rejects(() => jobs.start._handler(ctx, { exerciseId: "exercise", description: "Different movement" }), /already/);
  await jobs.expire._handler(ctx, { jobId: edited });
  const pending = await jobs.startDraft._handler(ctx, { name: "Draft lift", exerciseType: "dumbbell", description: "  " });
  assert.equal(docs.get(pending).description, undefined, "Blank descriptions fall back to name and type");
  const adopted = await createExercise._handler(ctx, { name: "Draft lift", exerciseType: "dumbbell", icon: `generated:${pending}` });
  assert.equal(docs.get(pending).exerciseId, adopted._id);
  assert.equal(docs.get(pending).acknowledged, false);
  await jobs.claim._handler(ctx, { jobId: pending });
  await jobs.finish._handler(ctx, { jobId: pending, storageId: "adopted-image" });
  assert.equal(docs.get(pending).status, "succeeded");
  assert.equal(docs.get(adopted._id).icon, `generated:${pending}`);
  await jobs.cleanupDraft._handler(ctx, { jobId: pending });
  assert.equal(docs.has(pending), true, "Saved exercise art must survive abandoned-draft cleanup");
  console.log("Exercise icon regression passed: authentication, owner privacy, durable scheduling, deduplication, OpenRouter reference upload, success, acknowledgement, stale edits, timeout, failure and quota.");
} finally {
  globalThis.fetch = oldFetch;
  if (oldKey === undefined) delete process.env.OPENROUTER_API_KEY; else process.env.OPENROUTER_API_KEY = oldKey;
  if (oldLegacy === undefined) delete process.env.openrouter; else process.env.openrouter = oldLegacy;
  await fs.rm(temp, { recursive: true, force: true });
}

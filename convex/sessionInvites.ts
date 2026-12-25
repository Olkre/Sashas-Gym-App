import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { canViewProfileTraining } from "./profilePrivacy";

const personValidator = v.object({ userId: v.id("users"), name: v.string(), imageUrl: v.union(v.string(), v.null()) });
const exerciseValidator = v.object({
  _id: v.id("sessionExercises"), exerciseId: v.id("exercises"), exerciseName: v.string(),
  exerciseType: v.string(), icon: v.union(v.string(), v.null()),
  sets: v.array(v.object({ _id: v.id("exerciseSets"), order: v.number(), metrics: v.any(), notes: v.optional(v.string()) })),
});
const inviteValidator = v.object({
  id: v.id("sessionInvites"), status: v.literal("accepted"),
  person: personValidator, isIncoming: v.boolean(),
});
const MAX_EXERCISES = 100;
const MAX_SESSION_SETS = 1000;
const POSITION_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

type SharedExercise = { exerciseId: Id<"exercises">; position: string };
type HiddenExercise = { exerciseId: Id<"exercises">; userId: Id<"users"> };

/** Lexicographic midpoint. Appending passes `after = null`. */
export function positionBetween(before: string | null, after: string | null): string {
  if (before !== null && after !== null && before >= after) {
    return `${before}${POSITION_ALPHABET[Math.floor(POSITION_ALPHABET.length / 2)]}`;
  }
  const start = before ?? "";
  const end = after ?? "";
  let prefix = "";
  for (let index = 0; index < 48; index += 1) {
    const left = index < start.length ? POSITION_ALPHABET.indexOf(start[index] ?? "") : 0;
    const right = index < end.length ? POSITION_ALPHABET.indexOf(end[index] ?? "") : POSITION_ALPHABET.length;
    if (left < 0 || right < 0) {
      return `${prefix}${POSITION_ALPHABET[Math.floor(POSITION_ALPHABET.length / 2)]}`;
    }
    if (right - left > 1) {
      return `${prefix}${POSITION_ALPHABET[Math.floor((left + right) / 2)]}`;
    }
    prefix += POSITION_ALPHABET[Math.max(left, 0)];
  }
  return `${prefix}${POSITION_ALPHABET[Math.floor(POSITION_ALPHABET.length / 2)]}`;
}

export function initialPositions(exerciseIds: readonly Id<"exercises">[]): SharedExercise[] {
  let previous: string | null = null;
  return exerciseIds.map((exerciseId) => {
    const position = positionBetween(previous, null);
    previous = position;
    return { exerciseId, position };
  });
}

function sortShared(exercises: readonly SharedExercise[]): SharedExercise[] {
  return [...exercises].sort((a, b) => (a.position < b.position ? -1 : a.position > b.position ? 1 : 0));
}

/**
 * Reorder the exercises the caller knows about without dropping exercises
 * they have not seen yet. Omitted ids stay in their current slots.
 */
export function mergeExerciseOrder(
  currentIds: readonly Id<"exercises">[],
  desiredIds: readonly Id<"exercises">[],
): Id<"exercises">[] {
  const current: Id<"exercises">[] = [];
  const seenCurrent = new Set<string>();
  for (const id of currentIds) {
    if (seenCurrent.has(id)) continue;
    seenCurrent.add(id);
    current.push(id);
  }
  const desired: Id<"exercises">[] = [];
  const seenDesired = new Set<string>();
  for (const id of desiredIds) {
    if (seenDesired.has(id)) continue;
    seenDesired.add(id);
    desired.push(id);
  }
  const known = new Set(desired.filter((id) => seenCurrent.has(id)));
  const desiredKnown = desired.filter((id) => known.has(id));
  let knownIndex = 0;
  const merged: Id<"exercises">[] = [];
  for (const id of current) {
    if (!known.has(id)) {
      merged.push(id);
      continue;
    }
    const next = desiredKnown[knownIndex];
    if (next) {
      merged.push(next);
      knownIndex += 1;
    }
  }
  for (const id of desired) {
    if (seenCurrent.has(id) || merged.includes(id)) continue;
    const desiredIndex = desired.indexOf(id);
    const predecessor = [...desired.slice(0, desiredIndex)].reverse().find((item) => merged.includes(item));
    const successor = desired.slice(desiredIndex + 1).find((item) => merged.includes(item));
    if (predecessor) merged.splice(merged.indexOf(predecessor) + 1, 0, id);
    else if (successor) merged.splice(merged.indexOf(successor), 0, id);
    else merged.push(id);
  }
  return merged;
}

function sameMetricValue(left: unknown, right: unknown): boolean {
  if (left === right) return true;
  if (left == null && right == null) return true;
  return typeof left === "number" && typeof right === "number" && left === right;
}

/**
 * Three-way merge for one set. A field changes only when this client changed
 * it and the server copy is still the value they based the edit on.
 * Conflicting fields keep the server value.
 */
export function mergeMetricFields(
  current: Record<string, unknown>,
  base: Record<string, unknown> | undefined,
  incoming: Record<string, unknown>,
): Record<string, unknown> {
  if (!base || base.kind !== incoming.kind || current.kind !== incoming.kind) {
    return { ...current, ...incoming };
  }
  const merged: Record<string, unknown> = { ...current, kind: incoming.kind };
  for (const key of Object.keys(incoming)) {
    if (key === "kind" || incoming[key] === undefined) continue;
    const clientChanged = !sameMetricValue(base[key], incoming[key]);
    const serverChanged = !sameMetricValue(base[key], current[key]);
    if (clientChanged && !serverChanged) merged[key] = incoming[key];
  }
  return merged;
}

export function mergeNotes(
  current: string | undefined,
  base: string | undefined,
  incoming: string | undefined,
): string | undefined {
  const clientChanged = (incoming ?? "") !== (base ?? "");
  const serverChanged = (current ?? "") !== (base ?? "");
  if (clientChanged && !serverChanged) {
    return incoming && incoming.length > 0 ? incoming : undefined;
  }
  return current;
}

function metricsHaveLoggedWork(metrics: {
  kind?: string;
  reps?: number;
  weightLb?: number;
  durationSeconds?: number;
  durationMinutes?: number;
  distanceMiles?: number;
  calories?: number;
} | null | undefined): boolean {
  if (!metrics) return false;
  if (metrics.kind === "holds") return (metrics.durationSeconds ?? 0) > 0;
  if (metrics.kind === "activity") return (metrics.durationMinutes ?? 0) > 0;
  if (metrics.kind === "cardio") {
    return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0 || (metrics.calories ?? 0) > 0;
  }
  return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0;
}

async function blocked(ctx: QueryCtx, a: Id<"users">, b: Id<"users">) {
  const checks = await Promise.all([ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", a).eq("blockedUserId", b)).first(),
    ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", b).eq("blockedUserId", a)).first()]);
  return checks.some(Boolean);
}

async function canLink(ctx: QueryCtx, a: Id<"users">, b: Id<"users">) {
  if (a === b || await blocked(ctx, a, b)) return false;
  const follows = await Promise.all([
    ctx.db.query("userFriends").withIndex("by_user_friend", q => q.eq("userId", a).eq("friendUserId", b)).first(),
    ctx.db.query("userFriends").withIndex("by_user_friend", q => q.eq("userId", b).eq("friendUserId", a)).first(),
  ]);
  return follows.every(Boolean);
}

async function person(ctx: QueryCtx, userId: Id<"users">) {
  const user = await ctx.db.get(userId);
  if (!user) return null;
  const profile = await ctx.db.query("profiles").withIndex("by_user", q => q.eq("userId", userId)).first();
  const record = user as Record<string, unknown>;
  const fallback = ["image", "picture", "avatarUrl", "imageUrl", "profileImageUrl"]
    .map(key => record[key]).find((url): url is string => typeof url === "string" && url.trim().length > 0);
  return { userId, name: user.name?.trim() || "Gym friend",
    imageUrl: (profile?.imageStorageId ? await ctx.storage.getUrl(profile.imageStorageId) : null) ?? fallback ?? null };
}

async function ownedActiveSession(ctx: QueryCtx, sessionId: Id<"gymSessions">, userId: Id<"users">) {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId || session.status !== "active") throw new Error("Active session not found");
  return session;
}

/** The shared workout this session belongs to, as host, friend, or a later member. */
async function sessionInvite(ctx: QueryCtx, sessionId: Id<"gymSessions">) {
  const [host, friend, member] = await Promise.all([
    ctx.db.query("sessionInvites").withIndex("by_host_session", q => q.eq("hostSessionId", sessionId)).first(),
    ctx.db.query("sessionInvites").withIndex("by_friend_session", q => q.eq("friendSessionId", sessionId)).first(),
    ctx.db.query("sessionInviteMembers").withIndex("by_session", q => q.eq("sessionId", sessionId)).first(),
  ]);
  if (host ?? friend) return host ?? friend;
  return member ? await ctx.db.get(member.inviteId) : null;
}

/** Host plus up to three partners share one workout. */
export const MAX_LINK_PARTICIPANTS = 4;

type Participant = {
  userId: Id<"users">;
  sessionId: Id<"gymSessions">;
  role: "host" | "friend" | "member";
  memberId?: Id<"sessionInviteMembers">;
};

async function extraMembers(ctx: QueryCtx, inviteId: Id<"sessionInvites">) {
  const rows = await ctx.db.query("sessionInviteMembers").withIndex("by_invite", q => q.eq("inviteId", inviteId)).take(MAX_LINK_PARTICIPANTS);
  return [...rows].sort((a, b) => a.joinedAt - b.joinedAt || String(a._id).localeCompare(String(b._id)));
}

/** Everyone in a shared workout, in join order: host, friend, then later members. */
async function participantsOf(ctx: QueryCtx, invite: Doc<"sessionInvites">): Promise<Participant[]> {
  const extras = await extraMembers(ctx, invite._id);
  const people: Participant[] = [
    { userId: invite.hostUserId, sessionId: invite.hostSessionId, role: "host" },
    { userId: invite.friendUserId, sessionId: invite.friendSessionId, role: "friend" },
  ];
  for (const member of extras) {
    if (people.some((item) => item.userId === member.userId || item.sessionId === member.sessionId)) continue;
    people.push({ userId: member.userId, sessionId: member.sessionId, role: "member", memberId: member._id });
  }
  return people;
}

/** The other participants this user may still see and record: unblocked mutual follows. */
async function linkedPeers(ctx: QueryCtx, invite: Doc<"sessionInvites">, userId: Id<"users">): Promise<Participant[]> {
  const people = await participantsOf(ctx, invite);
  const peers: Participant[] = [];
  for (const item of people) {
    if (item.userId === userId) continue;
    if (await canLink(ctx, userId, item.userId)) peers.push(item);
  }
  return peers;
}

/**
 * Take one person out of a shared workout. Their own session and sets stay.
 * A group that drops below two people is released; otherwise the next
 * participant fills the host or friend slot the leaver held.
 */
async function removeParticipant(ctx: MutationCtx, invite: Doc<"sessionInvites">, userId: Id<"users">) {
  const extras = await extraMembers(ctx, invite._id);
  const hidden = (invite.hiddenExerciseIds ?? []).filter((item) => item.userId !== userId);
  const member = extras.find((item) => item.userId === userId);
  if (member) {
    await ctx.db.delete(member._id);
    await ctx.db.patch(invite._id, { hiddenExerciseIds: hidden });
  } else {
    if (userId !== invite.hostUserId && userId !== invite.friendUserId) return;
    const next = extras[0];
    if (!next) {
      await ctx.db.delete(invite._id);
      return;
    }
    const promoted = userId === invite.hostUserId
      ? { hostUserId: invite.friendUserId, hostSessionId: invite.friendSessionId, friendUserId: next.userId, friendSessionId: next.sessionId }
      : { friendUserId: next.userId, friendSessionId: next.sessionId };
    await ctx.db.delete(next._id);
    await ctx.db.patch(invite._id, { ...promoted, hiddenExerciseIds: hidden });
  }
  // Nobody left is training: release the group, as finishing would have.
  const rest = await ctx.db.get(invite._id);
  if (!rest) return;
  for (const participant of await participantsOf(ctx, rest)) {
    if ((await ctx.db.get(participant.sessionId))?.status === "active") return;
  }
  await deleteGroup(ctx, rest);
}

async function deleteGroup(ctx: MutationCtx, invite: Doc<"sessionInvites">) {
  for (const member of await extraMembers(ctx, invite._id)) await ctx.db.delete(member._id);
  await ctx.db.delete(invite._id);
}

/** Every shared workout this user is part of, newest links included. */
async function groupsForUser(ctx: QueryCtx, userId: Id<"users">): Promise<Doc<"sessionInvites">[]> {
  const [hosted, joined, memberships] = await Promise.all([
    ctx.db.query("sessionInvites").withIndex("by_host_user", q => q.eq("hostUserId", userId)).take(1001),
    ctx.db.query("sessionInvites").withIndex("by_friend_user", q => q.eq("friendUserId", userId)).take(1001),
    ctx.db.query("sessionInviteMembers").withIndex("by_user", q => q.eq("userId", userId)).take(1001),
  ]);
  if (hosted.length > 1000 || joined.length > 1000 || memberships.length > 1000) {
    throw new Error("Please contact support to remove session invitations");
  }
  const groups = new Map<string, Doc<"sessionInvites">>();
  for (const invite of [...hosted, ...joined]) groups.set(invite._id, invite);
  for (const member of memberships) {
    if (groups.has(member.inviteId)) continue;
    const invite = await ctx.db.get(member.inviteId);
    if (invite) groups.set(invite._id, invite);
  }
  return [...groups.values()];
}

/**
 * The partner whose history or sets a client asks about. Without an explicit
 * user, the first partner still training (older one-partner clients).
 */
export async function linkedPartner(
  ctx: QueryCtx,
  ownSessionId: Id<"gymSessions">,
  userId: Id<"users">,
  partnerUserId?: Id<"users">,
): Promise<{ userId: Id<"users">; sessionId: Id<"gymSessions"> } | null> {
  const invite = await sessionInvite(ctx, ownSessionId);
  if (!invite || invite.status !== "accepted") return null;
  const peers = await linkedPeers(ctx, invite, userId);
  if (partnerUserId) {
    const peer = peers.find((item) => item.userId === partnerUserId);
    return peer ? { userId: peer.userId, sessionId: peer.sessionId } : null;
  }
  for (const peer of peers) {
    const session = await ctx.db.get(peer.sessionId);
    if (session?.status === "active") return { userId: peer.userId, sessionId: peer.sessionId };
  }
  return peers[0] ? { userId: peers[0].userId, sessionId: peers[0].sessionId } : null;
}

async function exercisesWithSets(ctx: QueryCtx, sessionId: Id<"gymSessions">) {
  const rows = await ctx.db.query("sessionExercises").withIndex("by_session_order", q => q.eq("sessionId", sessionId)).take(MAX_EXERCISES + 1);
  if (rows.length > MAX_EXERCISES) throw new Error("Too many exercises to link this session");
  const allSets = await ctx.db.query("exerciseSets").withIndex("by_session_order", q => q.eq("sessionId", sessionId)).take(MAX_SESSION_SETS + 1);
  if (allSets.length > MAX_SESSION_SETS) throw new Error("Too many sets to display this session");
  const setsByExercise = new Map<string, typeof allSets>();
  for (const set of allSets) {
    const key = String(set.sessionExerciseId);
    const group = setsByExercise.get(key) ?? [];
    group.push(set);
    setsByExercise.set(key, group);
  }
  return Promise.all(rows.map(async row => {
    const exercise = await ctx.db.get(row.exerciseId);
    const sets = setsByExercise.get(String(row._id)) ?? [];
    return { _id: row._id, exerciseId: row.exerciseId, exerciseName: exercise?.name ?? "Exercise",
      exerciseType: exercise?.exerciseType ?? "general", icon: exercise?.icon ?? null,
      sets: sets.map(set => ({ _id: set._id, order: set.order, metrics: set.metrics, notes: set.notes })) };
  }));
}

function hiddenFor(invite: Doc<"sessionInvites">, userId: Id<"users">, exerciseId: Id<"exercises">) {
  return (invite.hiddenExerciseIds ?? []).some((item) => item.exerciseId === exerciseId && item.userId === userId);
}

async function orderedExerciseIds(ctx: MutationCtx, sessionId: Id<"gymSessions">): Promise<Id<"exercises">[]> {
  const rows = await ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(MAX_EXERCISES + 1);
  const ids: Id<"exercises">[] = [];
  const seen = new Set<string>();
  for (const row of [...rows].sort((a, b) => a.order - b.order)) {
    if (seen.has(row.exerciseId)) continue;
    seen.add(row.exerciseId);
    ids.push(row.exerciseId);
  }
  return ids;
}

async function readSharedList(ctx: MutationCtx, invite: Doc<"sessionInvites">): Promise<{
  exercises: SharedExercise[];
  removed: Id<"exercises">[];
  hidden: HiddenExercise[];
}> {
  const hidden = invite.hiddenExerciseIds ?? [];
  const removed = invite.removedExerciseIds ?? [];
  if (invite.sharedExercises) return { exercises: invite.sharedExercises, removed, hidden };
  const union: Id<"exercises">[] = [];
  for (const participant of await participantsOf(ctx, invite)) {
    for (const id of await orderedExerciseIds(ctx, participant.sessionId)) if (!union.includes(id)) union.push(id);
  }
  return { exercises: initialPositions(union.filter((id) => !removed.includes(id))), removed, hidden };
}

async function writeSharedList(
  ctx: MutationCtx,
  invite: Doc<"sessionInvites">,
  exercises: SharedExercise[],
  removed: Id<"exercises">[],
  hidden: HiddenExercise[],
) {
  const cappedRemoved = removed.slice(-MAX_EXERCISES);
  const cappedHidden = hidden.slice(-MAX_EXERCISES);
  await ctx.db.patch(invite._id, {
    sharedExercises: sortShared(exercises).slice(0, MAX_EXERCISES),
    removedExerciseIds: cappedRemoved,
    hiddenExerciseIds: cappedHidden,
  });
  invite.sharedExercises = sortShared(exercises).slice(0, MAX_EXERCISES);
  invite.removedExerciseIds = cappedRemoved;
  invite.hiddenExerciseIds = cappedHidden;
}

async function alignSessionOrders(ctx: MutationCtx, sessionId: Id<"gymSessions">, exercises: readonly SharedExercise[]) {
  const session = await ctx.db.get(sessionId);
  if (!session || session.status !== "active") return;
  const rows = await ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(MAX_EXERCISES + 1);
  const rank = new Map(sortShared(exercises).map((item, index) => [item.exerciseId as string, index]));
  const ordered = [...rows].sort((a, b) => {
    const left = rank.get(a.exerciseId as string);
    const right = rank.get(b.exerciseId as string);
    if (left !== undefined && right !== undefined && left !== right) return left - right;
    if (left !== undefined) return -1;
    if (right !== undefined) return 1;
    return a.order - b.order || String(a._id).localeCompare(String(b._id));
  });
  const now = Date.now();
  let changed = false;
  for (let index = 0; index < ordered.length; index += 1) {
    const row = ordered[index];
    if (!row || row.order === index + 1) continue;
    await ctx.db.patch(row._id, { order: index + 1, updatedAt: now });
    changed = true;
  }
  if (changed) await ctx.db.patch(sessionId, { updatedAt: now });
}

async function alignLinkedOrders(ctx: MutationCtx, invite: Doc<"sessionInvites">, exercises: readonly SharedExercise[]) {
  for (const participant of await participantsOf(ctx, invite)) {
    await alignSessionOrders(ctx, participant.sessionId, exercises);
  }
}

function clearExerciseMarks(
  removed: Id<"exercises">[],
  hidden: HiddenExercise[],
  exerciseId: Id<"exercises">,
) {
  return {
    removed: removed.filter((id) => id !== exerciseId),
    hidden: hidden.filter((item) => item.exerciseId !== exerciseId),
  };
}

/** Copy the exercise choice only. Each session owns its sets and its totals. */
async function addLinkedExercise(
  ctx: MutationCtx,
  sessionId: Id<"gymSessions">,
  exerciseId: Id<"exercises">,
  options?: { overrideRemoval?: boolean },
) {
  const session = await ctx.db.get(sessionId);
  if (!session || session.status !== "active") return;
  const invite = await sessionInvite(ctx, sessionId);
  if (invite && !options?.overrideRemoval) {
    if ((invite.removedExerciseIds ?? []).includes(exerciseId)) return;
    if (hiddenFor(invite, session.userId, exerciseId)) return;
  }
  const existing = await ctx.db.query("sessionExercises").withIndex("by_session_exercise", (q) => q.eq("sessionId", sessionId).eq("exerciseId", exerciseId)).first();
  if (!existing) {
    const rows = await ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(MAX_EXERCISES);
    if (rows.length >= MAX_EXERCISES) throw new Error("A linked session can have at most 100 exercises");
    const exercise = await ctx.db.get(exerciseId);
    if (!exercise || exercise.isArchived) return;
    const now = Date.now();
    // No initial set: the participant's normal editor creates their own draft.
    await ctx.db.insert("sessionExercises", { sessionId, exerciseId, order: (rows[rows.length - 1]?.order ?? 0) + 1, createdAt: now, updatedAt: now });
    await ctx.db.patch(sessionId, { updatedAt: now });
  }
  if (!invite || invite.status !== "accepted") return;
  const shared = await readSharedList(ctx, invite);
  const marks = options?.overrideRemoval
    ? clearExerciseMarks(shared.removed, shared.hidden, exerciseId)
    : { removed: shared.removed, hidden: shared.hidden };
  let exercises = sortShared(shared.exercises);
  if (!exercises.some((item) => item.exerciseId === exerciseId)) {
    const last = exercises[exercises.length - 1]?.position ?? null;
    exercises = [...exercises, { exerciseId, position: positionBetween(last, null) }];
  }
  await writeSharedList(ctx, invite, exercises, marks.removed, marks.hidden);
  await alignLinkedOrders(ctx, invite, exercises);
}

/**
 * Called by the existing add-exercise mutation, after its ownership check.
 * `ensure` is a new exercise the caller just added. `backfill` only fills a
 * partner row that was never created, and will not undo their removal.
 */
export async function mirrorInvitedExercise(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  exerciseId: Id<"exercises">,
  mode: "ensure" | "backfill" = "ensure",
) {
  if (session.status !== "active") return;
  const invite = await sessionInvite(ctx, session._id);
  if (!invite || invite.status !== "accepted") return;
  for (const peer of await linkedPeers(ctx, invite, session.userId)) {
    const other = await ctx.db.get(peer.sessionId);
    if (other?.status !== "active") continue;
    await addLinkedExercise(ctx, peer.sessionId, exerciseId, { overrideRemoval: mode === "ensure" });
  }
}

async function sessionHasExercise(ctx: MutationCtx, sessionId: Id<"gymSessions">, exerciseId: Id<"exercises">) {
  const row = await ctx.db.query("sessionExercises").withIndex("by_session_exercise", (q) => q.eq("sessionId", sessionId).eq("exerciseId", exerciseId)).first();
  return row !== null;
}

/** Drop an empty mirrored copy. Keep the other person's logged sets. */
export async function propagateLinkedExerciseRemoval(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  exerciseId: Id<"exercises">,
) {
  if (session.status !== "active") return;
  const invite = await sessionInvite(ctx, session._id);
  if (!invite || invite.status !== "accepted") return;
  const peers = await linkedPeers(ctx, invite, session.userId);
  if (peers.length === 0) return;
  for (const peer of peers) {
    const other = await ctx.db.get(peer.sessionId);
    if (other?.status !== "active") continue;
    const row = await ctx.db.query("sessionExercises").withIndex("by_session_exercise", (q) => q.eq("sessionId", peer.sessionId).eq("exerciseId", exerciseId)).first();
    if (!row) continue;
    const sets = await ctx.db.query("exerciseSets").withIndex("by_session_exercise", (q) => q.eq("sessionExerciseId", row._id)).take(201);
    if (sets.some((set) => metricsHaveLoggedWork(set.metrics))) continue;
    for (const set of sets) await ctx.db.delete(set._id);
    await ctx.db.delete(row._id);
    await ctx.db.patch(peer.sessionId, {
      totalSets: Math.max(0, (other.totalSets ?? 0) - sets.length),
      updatedAt: Date.now(),
    });
  }
  const shared = await readSharedList(ctx, invite);
  const missing: Id<"users">[] = [];
  const participants = await participantsOf(ctx, invite);
  for (const participant of participants) {
    if (!await sessionHasExercise(ctx, participant.sessionId, exerciseId)) missing.push(participant.userId);
  }
  let exercises = shared.exercises;
  let removed = shared.removed;
  let hidden = shared.hidden.filter((item) => item.exerciseId !== exerciseId);
  if (missing.length === participants.length) {
    exercises = exercises.filter((item) => item.exerciseId !== exerciseId);
    if (!removed.includes(exerciseId)) removed = [...removed, exerciseId];
  } else {
    // Someone still has logged sets; the others don't grow it back.
    hidden = [...hidden, ...missing.map((userId) => ({ exerciseId, userId }))];
  }
  await writeSharedList(ctx, invite, exercises, removed, hidden);
  await alignLinkedOrders(ctx, invite, exercises);
}

/** True while this active session still has an accepted, mutual workout link. */
export async function sessionHasActiveLink(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
): Promise<boolean> {
  if (session.status !== "active") return false;
  const invite = await sessionInvite(ctx, session._id);
  if (!invite || invite.status !== "accepted") return false;
  return (await linkedPeers(ctx, invite, session.userId)).length > 0;
}

export async function linkedCommitShouldSkipExercise(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  exerciseId: Id<"exercises">,
  hasMeaningfulSets: boolean,
  rowExists: boolean,
): Promise<boolean> {
  if (rowExists || hasMeaningfulSets || session.status !== "active") return false;
  const invite = await sessionInvite(ctx, session._id);
  if (!invite || invite.status !== "accepted") return false;
  if ((invite.removedExerciseIds ?? []).includes(exerciseId)) return true;
  return hiddenFor(invite, session.userId, exerciseId);
}

/** Apply one participant's order without dropping exercises only the other phone knows about. */
export async function applyLinkedExerciseReorder(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  desiredExerciseIds: Id<"exercises">[],
): Promise<boolean> {
  if (session.status !== "active") return false;
  const invite = await sessionInvite(ctx, session._id);
  if (!invite || invite.status !== "accepted") return false;
  if ((await linkedPeers(ctx, invite, session.userId)).length === 0) return false;
  const shared = await readSharedList(ctx, invite);
  const currentIds = sortShared(shared.exercises).map((item) => item.exerciseId);
  const merged = mergeExerciseOrder(currentIds.length > 0 ? currentIds : await orderedExerciseIds(ctx, session._id), desiredExerciseIds);
  const exercises = initialPositions(merged);
  await writeSharedList(ctx, invite, exercises, shared.removed, shared.hidden);
  await alignLinkedOrders(ctx, invite, exercises);
  return true;
}

/** A deleted or cancelled workout leaves its group; the others keep training together. */
export async function deleteSessionInvites(ctx: MutationCtx, sessionId: Id<"gymSessions">) {
  const invite = await sessionInvite(ctx, sessionId);
  if (!invite) return;
  const participant = (await participantsOf(ctx, invite)).find((item) => item.sessionId === sessionId);
  if (participant) await removeParticipant(ctx, invite, participant.userId);
  else await deleteGroup(ctx, invite);
}

/** Keep the link while anyone is training; release it after everyone finishes. */
export async function finishSessionInvites(ctx: MutationCtx, sessionId: Id<"gymSessions">) {
  const invite = await sessionInvite(ctx, sessionId);
  if (!invite) return;
  for (const participant of await participantsOf(ctx, invite)) {
    if (participant.sessionId === sessionId) continue;
    const other = await ctx.db.get(participant.sessionId);
    if (other?.status === "active") return;
  }
  await deleteGroup(ctx, invite);
}

/**
 * Revoking a follow or blocking separates the two people. The person who
 * acted (`a`) leaves any workout they share with `b`, so nobody can remove
 * someone else from a group by unfollowing them; a pair simply unlinks.
 */
export async function unlinkUsersSessions(ctx: MutationCtx, a: Id<"users">, b: Id<"users">) {
  const groups = await groupsForUser(ctx, a);
  if (groups.length > 100) throw new Error("Too many linked sessions to unlink at once");
  for (const invite of groups) {
    const people = await participantsOf(ctx, invite);
    if (people.some((item) => item.userId === b)) await removeParticipant(ctx, invite, a);
  }
}

export async function deleteUserSessionInvites(ctx: MutationCtx, userId: Id<"users">) {
  // Historical links are small, but fail atomically instead of leaving personal data behind.
  for (const invite of await groupsForUser(ctx, userId)) await removeParticipant(ctx, invite, userId);
  const leftovers = await ctx.db.query("sessionInviteMembers").withIndex("by_user", q => q.eq("userId", userId)).take(1001);
  for (const row of leftovers) await ctx.db.delete(row._id);
  const presence = await ctx.db.query("userPresence").withIndex("by_user", q => q.eq("userId", userId)).take(10);
  for (const row of presence) await ctx.db.delete(row._id);
}

/**
 * The caller's current shared workout, if any: who is in it and whether a
 * new person could join. Joining needs a mutual follow with everyone.
 */
async function currentGroup(ctx: QueryCtx, userId: Id<"users">) {
  const session = await ctx.db.query("gymSessions").withIndex("by_user_status_started_at", q => q.eq("userId", userId).eq("status", "active")).order("desc").first();
  const invite = session ? await sessionInvite(ctx, session._id) : null;
  const people = invite ? await participantsOf(ctx, invite) : [];
  return { session, invite, people };
}

async function canJoinGroup(ctx: QueryCtx, people: readonly Participant[], userId: Id<"users">) {
  if (people.length >= MAX_LINK_PARTICIPANTS) return false;
  for (const item of people) {
    if (item.userId === userId || !await canLink(ctx, item.userId, userId)) return false;
  }
  return true;
}

export const candidates = query({
  args: {}, returns: v.array(personValidator),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const group = await currentGroup(ctx, userId);
    if (group.people.length >= MAX_LINK_PARTICIPANTS) return [];
    const follows = await ctx.db.query("userFriends").withIndex("by_user", q => q.eq("userId", userId)).take(100);
    const people = await Promise.all(follows.map(async follow => {
      if (!await canLink(ctx, userId, follow.friendUserId)) return null;
      // Already in a shared workout: only people everyone there can link with.
      if (group.invite && !await canJoinGroup(ctx, group.people, follow.friendUserId)) return null;
      return person(ctx, follow.friendUserId);
    }));
    return people.filter((value): value is NonNullable<typeof value> => value !== null).sort((a, b) => a.name.localeCompare(b.name));
  },
});

/** A friend counts as online for this long after their app last pinged. */
const PRESENCE_ONLINE_MS = 5 * 60_000;
/** Pings closer together than this don't write, to keep presence cheap. */
const PRESENCE_WRITE_MS = 60_000;

/** The app calls this while it's open, so mutual follows can see you're online. */
export const ping = mutation({
  args: {}, returns: v.null(),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const now = Date.now();
    const row = await ctx.db.query("userPresence").withIndex("by_user", q => q.eq("userId", userId)).first();
    if (!row) await ctx.db.insert("userPresence", { userId, lastSeenAt: now });
    else if (now - row.lastSeenAt >= PRESENCE_WRITE_MS) await ctx.db.patch(row._id, { lastSeenAt: now });
    return null;
  },
});

/**
 * People you could link with right now: mutual follows who are in a live
 * workout or have the app open. Live workouts come first, newest first.
 */
export const quickLinks = query({
  // The client sends the current minute so a cached result can't keep
  // someone "online" after they leave; the server still checks its own clock.
  args: { minute: v.optional(v.number()) },
  returns: v.array(v.object({ userId: v.id("users"), name: v.string(), imageUrl: v.union(v.string(), v.null()),
    status: v.union(v.literal("live"), v.literal("online")), since: v.number() })),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const now = Date.now();
    const mine = await currentGroup(ctx, userId);
    if (mine.people.length >= MAX_LINK_PARTICIPANTS) return [];
    const follows = await ctx.db.query("userFriends").withIndex("by_user", q => q.eq("userId", userId)).take(100);
    const rows = await Promise.all(follows.map(async follow => {
      const friendId = follow.friendUserId;
      if (!await canLink(ctx, userId, friendId) || !await canViewProfileTraining(ctx, userId, friendId)) return null;
      if (mine.people.some(item => item.userId === friendId)) return null;
      const [session, presence] = await Promise.all([
        ctx.db.query("gymSessions").withIndex("by_user_status_started_at", q => q.eq("userId", friendId).eq("status", "active")).order("desc").first(),
        ctx.db.query("userPresence").withIndex("by_user", q => q.eq("userId", friendId)).first(),
      ]);
      const online = presence && now - presence.lastSeenAt < PRESENCE_ONLINE_MS ? presence.lastSeenAt : null;
      if (!session && online === null) return null;
      const theirs = session ? await sessionInvite(ctx, session._id) : null;
      if (theirs) {
        // You can join their shared workout while you're not in another one
        // and it has room for someone everyone there follows back.
        if (mine.invite || !await canJoinGroup(ctx, await participantsOf(ctx, theirs), userId)) return null;
      } else if (mine.invite && !await canJoinGroup(ctx, mine.people, friendId)) {
        return null;
      }
      const who = await person(ctx, friendId);
      if (!who) return null;
      return session
        ? { ...who, status: "live" as const, since: session.startedAt }
        : { ...who, status: "online" as const, since: online ?? now };
    }));
    return rows.filter((row): row is NonNullable<typeof row> => row !== null)
      .sort((a, b) => a.status === b.status ? b.since - a.since : a.status === "live" ? -1 : 1)
      .slice(0, 6);
  },
});

const partnerValidator = v.object({
  person: personValidator,
  sessionId: v.id("gymSessions"),
  sessionStatus: v.string(),
  /** Started this shared workout; only they can remove someone else. */
  isHost: v.boolean(),
  exercises: v.array(exerciseValidator),
});

/**
 * Your linked workout: every partner you can still see, with their sets.
 * `invitation`, `friendExercises` and `friendSessionStatus` describe the
 * first partner still training, for clients built for two people.
 */
export const state = query({
  args: { sessionId: v.optional(v.id("gymSessions")) },
  returns: v.object({ sessionId: v.union(v.id("gymSessions"), v.null()), startedAt: v.union(v.number(), v.null()), me: v.union(personValidator, v.null()), invitation: v.union(inviteValidator, v.null()),
    ownExercises: v.array(exerciseValidator),
    friendExercises: v.array(exerciseValidator), friendSessionStatus: v.union(v.string(), v.null()),
    partners: v.optional(v.array(partnerValidator)),
    isHost: v.optional(v.boolean()),
    maxParticipants: v.optional(v.number()),
    canInvite: v.optional(v.boolean()) }),
  handler: async (ctx, args) => {
    const empty = { sessionId: null, startedAt: null, me: null, invitation: null, ownExercises: [], friendExercises: [], friendSessionStatus: null,
      partners: [], isHost: false, maxParticipants: MAX_LINK_PARTICIPANTS, canInvite: false };
    const userId = await getAuthUserId(ctx);
    if (!userId) return empty;
    const own = args.sessionId ? await ownedActiveSession(ctx, args.sessionId, userId) :
      await ctx.db.query("gymSessions").withIndex("by_user_status_started_at", q => q.eq("userId", userId).eq("status", "active")).order("desc").first();
    const result = { ...empty, sessionId: own?._id ?? null, startedAt: own?.startedAt ?? null, me: await person(ctx, userId), canInvite: own !== null };
    if (!own) return result;
    const invite = await sessionInvite(ctx, own._id);
    if (!invite) return result;
    const everyone = await participantsOf(ctx, invite);
    const partners = [];
    for (const peer of await linkedPeers(ctx, invite, userId)) {
      const [who, session] = await Promise.all([person(ctx, peer.userId), ctx.db.get(peer.sessionId)]);
      if (!who || !session) continue;
      partners.push({ person: who, sessionId: session._id, sessionStatus: session.status, isHost: peer.role === "host",
        exercises: await exercisesWithSets(ctx, session._id) });
    }
    if (partners.length === 0) return result;
    const isHost = invite.hostUserId === userId;
    const first = partners.find((item) => item.sessionStatus === "active") ?? partners[0]!;
    return { ...result,
      invitation: { id: invite._id, status: invite.status, person: first.person, isIncoming: !isHost },
      ownExercises: await exercisesWithSets(ctx, own._id),
      friendExercises: first.exercises,
      friendSessionStatus: first.sessionStatus,
      partners, isHost,
      canInvite: everyone.length < MAX_LINK_PARTICIPANTS };
  },
});

async function assertCanJoin(ctx: QueryCtx, people: readonly Participant[], userId: Id<"users">) {
  if (people.length >= MAX_LINK_PARTICIPANTS) {
    throw new Error(`This shared workout is full. Up to ${MAX_LINK_PARTICIPANTS} people can train together.`);
  }
  for (const item of people) {
    if (item.userId !== userId && !await canLink(ctx, item.userId, userId)) {
      throw new Error("Everyone in a shared workout must follow each other");
    }
  }
}

/** An offline friend gets an empty workout to link. */
async function startLinkedSession(ctx: MutationCtx, userId: Id<"users">): Promise<Doc<"gymSessions">> {
  const now = Date.now();
  const sessionId = await ctx.db.insert("gymSessions", { userId, status: "active",
    startedAt: now, createdAt: now, updatedAt: now, totalSets: 0, totalVolumeLb: 0, totalDurationMinutes: 0 });
  const session = await ctx.db.get(sessionId);
  if (!session) throw new Error("Could not start your friend’s session");
  return session;
}

/**
 * Add one more person's workout to a group. Exercises flow both ways, as
 * when two people link; sets are never copied.
 */
async function joinGroup(ctx: MutationCtx, invite: Doc<"sessionInvites">, session: Doc<"gymSessions">) {
  const people = await participantsOf(ctx, invite);
  if (people.length >= MAX_LINK_PARTICIPANTS) {
    throw new Error(`This shared workout is full. Up to ${MAX_LINK_PARTICIPANTS} people can train together.`);
  }
  const joining = await exercisesWithSets(ctx, session._id);
  const shared = await readSharedList(ctx, invite);
  for (const item of sortShared(shared.exercises)) await addLinkedExercise(ctx, session._id, item.exerciseId);
  for (const participant of people) {
    for (const exercise of joining) await addLinkedExercise(ctx, participant.sessionId, exercise.exerciseId);
  }
  await ctx.db.insert("sessionInviteMembers", { inviteId: invite._id, userId: session.userId, sessionId: session._id, joinedAt: Date.now() });
  const fresh = await ctx.db.get(invite._id);
  if (!fresh) return;
  const merged = await readSharedList(ctx, fresh);
  let exercises = sortShared(merged.exercises);
  for (const exercise of joining) {
    if (exercises.some((item) => item.exerciseId === exercise.exerciseId) || merged.removed.includes(exercise.exerciseId)) continue;
    exercises = [...exercises, { exerciseId: exercise.exerciseId, position: positionBetween(exercises[exercises.length - 1]?.position ?? null, null) }];
  }
  await writeSharedList(ctx, fresh, exercises, merged.removed, merged.hidden);
  await alignLinkedOrders(ctx, fresh, exercises);
}

export const invite = mutation({
  args: { sessionId: v.id("gymSessions"), friendUserId: v.id("users") }, returns: v.id("sessionInvites"),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const host = await ownedActiveSession(ctx, args.sessionId, userId);
    if (!await canLink(ctx, userId, args.friendUserId)) throw new Error("You must follow each other to link sessions");
    if (!await ctx.db.get(args.friendUserId)) throw new Error("Friend not found");
    const existing = await sessionInvite(ctx, args.sessionId);
    let friend = await ctx.db.query("gymSessions").withIndex("by_user_status_started_at", q =>
      q.eq("userId", args.friendUserId).eq("status", "active")).order("desc").first();
    const theirs = friend ? await sessionInvite(ctx, friend._id) : null;
    if (existing) {
      const people = await participantsOf(ctx, existing);
      if (people.some((item) => item.userId === args.friendUserId)) return existing._id;
      if (theirs) throw new Error("Your friend’s current session is already linked");
      await assertCanJoin(ctx, people, args.friendUserId);
      friend ??= await startLinkedSession(ctx, args.friendUserId);
      await joinGroup(ctx, existing, friend);
      return existing._id;
    }
    if (theirs) {
      // Joining a friend who already trains with others.
      await assertCanJoin(ctx, await participantsOf(ctx, theirs), userId);
      await joinGroup(ctx, theirs, host);
      return theirs._id;
    }
    const now = Date.now();
    friend ??= await startLinkedSession(ctx, args.friendUserId);
    const hostExercises = await exercisesWithSets(ctx, host._id);
    const friendExercises = await exercisesWithSets(ctx, friend._id);
    for (const exercise of hostExercises) await addLinkedExercise(ctx, friend._id, exercise.exerciseId);
    for (const exercise of friendExercises) await addLinkedExercise(ctx, host._id, exercise.exerciseId);
    const inviteId = await ctx.db.insert("sessionInvites", { hostUserId: userId, friendUserId: args.friendUserId,
      hostSessionId: args.sessionId, friendSessionId: friend._id, status: "accepted", createdAt: now });
    const created = await ctx.db.get(inviteId);
    if (created) {
      const shared = await readSharedList(ctx, created);
      await writeSharedList(ctx, created, shared.exercises, shared.removed, shared.hidden);
      await alignLinkedOrders(ctx, created, shared.exercises);
    }
    return inviteId;
  },
});

/**
 * Leave a shared workout, or (for the host) take one partner out of it.
 * With two people this unlinks both, as before. Everyone keeps their sets.
 */
export const remove = mutation({
  args: { invitationId: v.id("sessionInvites"), userId: v.optional(v.id("users")) }, returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const row = await ctx.db.get(args.invitationId);
    if (!row) return { ok: true };
    const people = await participantsOf(ctx, row);
    if (!people.some((item) => item.userId === userId)) throw new Error("Invitation not found");
    const target = args.userId ?? userId;
    if (target !== userId && row.hostUserId !== userId) {
      throw new Error("Only the person who started this shared workout can remove someone");
    }
    if (!people.some((item) => item.userId === target)) return { ok: true };
    await removeParticipant(ctx, row, target);
    return { ok: true };
  },
});

/** Ensure an exercise already in the host workout is present in the partner's linked workout. */
export const ensureLinkedExercise = mutation({
  args: { sessionId: v.id("gymSessions"), exerciseId: v.id("exercises") },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const ownSession = await ownedActiveSession(ctx, args.sessionId, userId);
    const invite = await sessionInvite(ctx, ownSession._id);
    const peers = invite && invite.status === "accepted" ? await linkedPeers(ctx, invite, userId) : [];
    if (peers.length === 0) throw new Error("Your sessions are no longer linked");
    const active: Id<"gymSessions">[] = [];
    for (const peer of peers) {
      const session = await ctx.db.get(peer.sessionId);
      if (session?.status === "active" && session.userId === peer.userId) active.push(session._id);
    }
    if (active.length === 0) throw new Error("Friend’s session is unavailable");
    const exercise = await ctx.db.get(args.exerciseId);
    if (!exercise || exercise.isArchived) throw new Error("Exercise is unavailable");
    await addLinkedExercise(ctx, ownSession._id, args.exerciseId, { overrideRemoval: true });
    for (const sessionId of active) await addLinkedExercise(ctx, sessionId, args.exerciseId, { overrideRemoval: true });
    return { ok: true };
  },
});

const partnerMetricsValidator = v.union(
  v.object({ kind: v.literal("strength"), reps: v.number(), weightLb: v.optional(v.number()) }),
  v.object({ kind: v.literal("holds"), durationSeconds: v.number(), quality: v.optional(v.number()), weightLb: v.optional(v.number()) }),
  v.object({ kind: v.literal("activity"), durationMinutes: v.optional(v.number()), effort: v.optional(v.number()) }),
  v.object({ kind: v.literal("cardio"), durationMinutes: v.optional(v.number()), distanceMiles: v.optional(v.number()), calories: v.optional(v.number()), effort: v.optional(v.number()) }),
);

/** Record the other participant's sets, only inside the current mutual workout link. */
export const savePartnerSets = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    sessionExerciseId: v.id("sessionExercises"),
    sets: v.array(v.object({
      clientSetId: v.string(),
      setId: v.optional(v.id("exerciseSets")),
      metrics: partnerMetricsValidator,
      notes: v.optional(v.string()),
      baseMetrics: v.optional(partnerMetricsValidator),
      baseNotes: v.optional(v.string()),
    })),
    removedSetIds: v.array(v.id("exerciseSets")),
  },
  returns: v.object({
    sets: v.array(v.object({
      clientSetId: v.string(),
      setId: v.id("exerciseSets"),
      metrics: partnerMetricsValidator,
      notes: v.optional(v.string()),
    })),
  }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    await ownedActiveSession(ctx, args.sessionId, userId);
    const link = await sessionInvite(ctx, args.sessionId);
    const peers = link ? await linkedPeers(ctx, link, userId) : [];
    if (peers.length === 0) throw new Error("Your sessions are no longer linked");
    // The exercise row names whose sets these are: any partner in the group.
    const row = await ctx.db.get(args.sessionExerciseId);
    const people = link ? await participantsOf(ctx, link) : [];
    const target = row ? people.find((item) => item.sessionId === row.sessionId && item.userId !== userId) : undefined;
    if (!row || !target) throw new Error("Partner exercise not found");
    if (!peers.some((item) => item.userId === target.userId)) throw new Error("Your sessions are no longer linked");
    const partnerSessionId = target.sessionId;
    const partnerSession = await ownedActiveSession(ctx, partnerSessionId, target.userId);
    if (args.sets.length > 200 || args.removedSetIds.length > 200) throw new Error("Too many sets to save at once");
    const exercise = await ctx.db.get(row.exerciseId);
    if (!exercise) throw new Error("Exercise not found");
    const kind = ["holds", "cardio", "activity"].includes(exercise.exerciseType) ? exercise.exerciseType : "strength";
    const clientIds = new Set<string>();
    const suppliedIds = new Set<string>();
    for (const set of args.sets) {
      if (!set.clientSetId || set.clientSetId.length > 100 || clientIds.has(set.clientSetId)) throw new Error("Invalid set key");
      clientIds.add(set.clientSetId);
      if (set.setId) {
        if (suppliedIds.has(set.setId) || args.removedSetIds.includes(set.setId)) throw new Error("Duplicate set reference");
        suppliedIds.add(set.setId);
      }
      if (set.metrics.kind !== kind) throw new Error("Incorrect metrics for this exercise");
      for (const [key, value] of Object.entries(set.metrics)) {
        if (key === "kind") continue;
        if (typeof value !== "number" || !Number.isFinite(value) || value < 0) throw new Error("Set values must be nonnegative numbers");
        if ((key === "reps" || key === "durationSeconds") && !Number.isInteger(value)) throw new Error("Reps and seconds must be whole numbers");
        if ((key === "quality" || key === "effort") && value > 100) throw new Error("Effort and quality must be between 0 and 100");
      }
      if ((set.notes?.length ?? 0) > 2000) throw new Error("Set note is too long");
    }
    const existing = await ctx.db.query("exerciseSets").withIndex("by_session_exercise_order", q => q.eq("sessionExerciseId", row._id)).take(201);
    if (existing.length > 200) throw new Error("Too many sets in this exercise");
    const byId = new Map(existing.map(set => [String(set._id), set]));
    const byClientId = new Map(existing.filter(set => set.clientSetId).map(set => [set.clientSetId!, set]));
    for (const id of args.removedSetIds) {
      const set = await ctx.db.get(id);
      if (set && (set.sessionExerciseId !== row._id || set.sessionId !== partnerSessionId)) throw new Error("Partner set not found");
    }
    for (const set of args.sets) {
      if (set.setId && !byId.has(set.setId)) throw new Error("A partner set changed. Refresh before saving again.");
    }
    for (const id of new Set(args.removedSetIds)) {
      if (byId.has(id)) await ctx.db.delete(id);
    }
    let order = existing.reduce((max, set) => Math.max(max, set.order), 0);
    const now = Date.now();
    const saved = [];
    const resolvedIds = new Set<string>();
    for (const set of args.sets) {
      const current = set.setId ? byId.get(set.setId) : byClientId.get(set.clientSetId);
      if (current && resolvedIds.has(current._id)) throw new Error("Duplicate set reference");
      if (current) resolvedIds.add(current._id);
      if (current && args.removedSetIds.includes(current._id)) throw new Error("Duplicate set reference");
      let setId;
      let savedMetrics: typeof set.metrics = set.metrics;
      let savedNotes = set.notes;
      if (current) {
        setId = current._id;
        const base = set.baseMetrics as unknown as Record<string, unknown> | undefined;
        const mergedMetrics = base
          ? mergeMetricFields(
              current.metrics as unknown as Record<string, unknown>,
              base,
              set.metrics as unknown as Record<string, unknown>,
            )
          : { ...current.metrics, ...set.metrics };
        const mergedNotes = base
          ? mergeNotes(current.notes, set.baseNotes, set.notes)
          : set.notes ?? current.notes;
        savedMetrics = mergedMetrics as typeof set.metrics;
        savedNotes = mergedNotes;
        await ctx.db.patch(setId, { metrics: savedMetrics, notes: savedNotes, updatedAt: now });
      } else {
        setId = await ctx.db.insert("exerciseSets", { sessionId: partnerSessionId, sessionExerciseId: row._id,
          clientSetId: set.clientSetId, order: ++order, metrics: set.metrics, notes: set.notes,
          createdAt: now, updatedAt: now });
      }
      saved.push({ clientSetId: set.clientSetId, setId, metrics: savedMetrics, notes: savedNotes });
    }
    const finalSets = await ctx.db.query("exerciseSets").withIndex("by_session_exercise_order", q => q.eq("sessionExerciseId", row._id)).take(201);
    if (finalSets.length > 200) throw new Error("Too many sets in this exercise");
    const sessionSets = await ctx.db.query("exerciseSets").withIndex("by_session_order", q => q.eq("sessionId", partnerSessionId)).take(MAX_SESSION_SETS + 1);
    if (sessionSets.length > MAX_SESSION_SETS) throw new Error("Too many sets in this session");
    await ctx.db.patch(row._id, { updatedAt: now });
    await ctx.db.patch(partnerSession._id, { totalSets: sessionSets.length, updatedAt: now });
    return { sets: saved };
  },
});

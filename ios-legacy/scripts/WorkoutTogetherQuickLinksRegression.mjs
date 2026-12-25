import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Runs the production quick-link handler against an in-memory database:
// only unblocked mutual follows who are live or recently online may appear.
let currentUser = 'me';
const context = {
  getAuthUserId: async () => currentUser,
  query: d => d, mutation: d => d,
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(context);
const source = fs.readFileSync('convex/sessionInvites.ts', 'utf8')
  .replace(/^import[\s\S]*?;\n/gm, '').replace(/export (const|async function|function) /g, '$1 ');
const privacy = fs.readFileSync('convex/profilePrivacy.ts', 'utf8')
  .replace(/^import[\s\S]*?;\n/gm, '').replace(/export async function /g, 'async function ');
vm.runInContext(stripTypeScriptTypes(privacy), context);
vm.runInContext(stripTypeScriptTypes(source) + '\nglobalThis.quickLinks = quickLinks; globalThis.ping = ping; globalThis.deleteUserSessionInvites = deleteUserSessionInvites;', context);

const now = Date.now();
let tables;
function reset() {
  currentUser = 'me';
  tables = {
    users: [{ _id: 'me', name: 'Me' }, { _id: 'live', name: 'Live Friend' }, { _id: 'online', name: 'Online Friend' },
      { _id: 'stale', name: 'Stale Friend' }, { _id: 'oneway', name: 'One Way' }, { _id: 'blocked', name: 'Blocked' },
      { _id: 'busy', name: 'Busy Friend' }, { _id: 'other', name: 'Other' }, { _id: 'private', name: 'Private Friend' }],
    profiles: [{ userId: 'private', isPrivate: true }],
    userFriends: ['live', 'online', 'stale', 'oneway', 'blocked', 'busy', 'private'].flatMap(id => [
      { userId: 'me', friendUserId: id }, ...(id === 'oneway' ? [] : [{ userId: id, friendUserId: 'me' }])]),
    userBlocks: [{ userId: 'blocked', blockedUserId: 'me' }],
    gymSessions: [
      { _id: 's-live', userId: 'live', status: 'active', startedAt: now - 60_000 },
      { _id: 's-oneway', userId: 'oneway', status: 'active', startedAt: now },
      { _id: 's-blocked', userId: 'blocked', status: 'active', startedAt: now },
      { _id: 's-busy', userId: 'busy', status: 'active', startedAt: now },
      { _id: 's-private', userId: 'private', status: 'active', startedAt: now },
    ],
    userPresence: [
      { _id: 'p1', userId: 'online', lastSeenAt: now - 30_000 },
      { _id: 'p2', userId: 'stale', lastSeenAt: now - 60 * 60_000 },
      { _id: 'p3', userId: 'oneway', lastSeenAt: now },
    ],
    sessionInvites: [{ _id: 'i1', hostUserId: 'busy', friendUserId: 'other', hostSessionId: 's-busy', friendSessionId: 's-other' }],
  };
}
function rows(table, filters) {
  return (tables[table] ?? []).filter(row => Object.entries(filters).every(([key, value]) => row[key] === value));
}
const db = {
  get: async id => Object.values(tables).flat().find(row => row._id === id) ?? null,
  query: table => ({
    withIndex: (_name, build) => {
      const filters = {};
      const q = { eq: (key, value) => { filters[key] = value; return q; } };
      build?.(q);
      const result = {
        order: () => result,
        first: async () => rows(table, filters)[0] ?? null,
        take: async count => rows(table, filters).slice(0, count),
        collect: async () => rows(table, filters),
      };
      return result;
    },
  }),
  insert: async (table, doc) => { const _id = `${table}-${tables[table].length + 1}`; tables[table].push({ _id, ...doc }); return _id; },
  patch: async (id, fields) => Object.assign(await db.get(id), fields),
  delete: async id => { for (const key of Object.keys(tables)) tables[key] = tables[key].filter(row => row._id !== id); },
};
const ctx = { db, storage: { getUrl: async () => null } };

reset();
const links = await context.quickLinks.handler(ctx, {});
assert.deepEqual(JSON.parse(JSON.stringify(links.map(row => [row.userId, row.status]))), [['live', 'live'], ['online', 'online']],
  'only unblocked mutual follows with public training who are live or recently online, live first');

// A friend training in a group with room shows up once everyone there follows you back.
reset();
tables.userFriends.push({ userId: 'me', friendUserId: 'other' }, { userId: 'other', friendUserId: 'me' });
tables.gymSessions.push({ _id: 's-other', userId: 'other', status: 'active', startedAt: now });
assert.ok((await context.quickLinks.handler(ctx, {})).some(row => row.userId === 'busy'), 'a group with room can be joined');
tables.sessionInviteMembers = [{ _id: 'm1', inviteId: 'i1', userId: 'x1', sessionId: 's-x1', joinedAt: 1 }, { _id: 'm2', inviteId: 'i1', userId: 'x2', sessionId: 's-x2', joinedAt: 2 }];
assert.ok(!(await context.quickLinks.handler(ctx, {})).some(row => row.userId === 'busy'), 'a full group of four is never offered');
// Already in a full group yourself: nobody to add.
reset();
tables.gymSessions.push({ _id: 's-me', userId: 'me', status: 'active', startedAt: now });
tables.sessionInvites.push({ _id: 'i2', hostUserId: 'me', friendUserId: 'live2', hostSessionId: 's-me', friendSessionId: 's-live2' });
tables.sessionInviteMembers = [{ _id: 'm3', inviteId: 'i2', userId: 'x3', sessionId: 's-x3', joinedAt: 1 }, { _id: 'm4', inviteId: 'i2', userId: 'x4', sessionId: 's-x4', joinedAt: 2 }];
assert.equal((await context.quickLinks.handler(ctx, {})).length, 0, 'a full workout offers no quick links');

currentUser = null;
assert.equal((await context.quickLinks.handler(ctx, {})).length, 0, 'signed out sees nobody');
assert.equal(await context.ping.handler(ctx, {}), null, 'signed out cannot record presence');

reset();
await context.ping.handler(ctx, {});
const mine = rows('userPresence', { userId: 'me' });
assert.equal(mine.length, 1, 'ping records presence for the caller only');
await context.ping.handler(ctx, {});
assert.equal(rows('userPresence', { userId: 'me' }).length, 1, 'repeat pings reuse the row');

await context.deleteUserSessionInvites(ctx, 'me');
assert.equal(rows('userPresence', { userId: 'me' }).length, 0, 'account deletion removes presence');
console.log('PASS: Workout together quick links stay limited to mutual follows and presence is deleted with the account');

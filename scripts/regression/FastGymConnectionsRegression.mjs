import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Execute the production owned-list handler against deterministic indexed reads.
let currentUser = 'me';
const context = {
  getAuthUserId: async () => currentUser,
  query: d => d, mutation: d => d, internalQuery: d => d, internalMutation: d => d,
  paginationOptsValidator: {}, paginationResultValidator: () => ({}),
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(context);
const source = fs.readFileSync('convex/users.ts', 'utf8').replace(/^import[\s\S]*?;\n/gm, '').replace(/export const /g, 'const ');
vm.runInContext(stripTypeScriptTypes(source) + '\nglobalThis.list = listConnections;', context);
let tables;
let seenOptions;
function reset() {
  currentUser = 'me';
  tables = {
    users: [{ _id: 'me' }, { _id: 'quiet', name: 'Quiet athlete', email: 'private@example.test' }, { _id: 'mutual', name: 'Mutual', image: 'provider' }, { _id: 'blocked', name: 'Blocked' }],
    profiles: [{ userId: 'quiet', isPrivate: true, imageStorageId: 'uploaded' }],
    userFriends: [
      { userId: 'me', friendUserId: 'quiet' }, { userId: 'me', friendUserId: 'mutual' },
      { userId: 'mutual', friendUserId: 'me' }, { userId: 'blocked', friendUserId: 'me' },
      { userId: 'me', friendUserId: 'blocked' }, { userId: 'me', friendUserId: 'deleted' },
    ],
    userBlocks: [{ userId: 'blocked', blockedUserId: 'me' }],
  };
}
const ctx = {
  storage: { getUrl: async id => `https://test.invalid/${id}` },
  db: {
    get: async id => tables.users.find(u => u._id === id) ?? null,
    query(table) {
      let filters = [], indexed = false;
      const values = () => tables[table].filter(row => filters.every(([k, v]) => row[k] === v));
      const query = {
        withIndex(name, configure) {
          indexed = true;
          const q = { eq(k, v) { filters.push([k, v]); return q; } };
          configure(q); return query;
        },
        order: () => query,
        first: async () => values()[0] ?? null,
        paginate: async options => {
          assert.ok(indexed);
          seenOptions = options;
          const start = Number(options.cursor ?? 0), rows = values();
          const page = rows.slice(start, start + options.numItems);
          return { page, isDone: start + page.length >= rows.length, continueCursor: String(start + page.length) };
        },
      };
      return query;
    },
  },
};
const call = (direction, cursor = null, numItems = 30) => context.list.handler(ctx, { direction, paginationOpts: { cursor, numItems } });
reset();
currentUser = null;
await assert.rejects(() => call('following'), /Unauthorized/);
reset();
const following = await call('following');
assert.deepEqual(Array.from(following.page, p => p.userId), ['quiet', 'mutual']);
assert.equal(following.page[0].imageUrl, 'https://test.invalid/uploaded');
assert.equal(following.page[0].isFollowing, true);
assert.equal(following.page[0].isFollowedBy, false);
assert.equal('email' in following.page[0], false, 'Never publish private account emails');
assert.equal('isPrivate' in following.page[0], false, 'Connection lists contain identity, never training or privacy metadata');
const followers = await call('followers');
assert.deepEqual(Array.from(followers.page, p => p.userId), ['mutual']);
assert.equal(followers.page[0].isFollowing, true);
assert.equal(followers.page[0].isFollowedBy, true);
await call('following', null, 1000);
assert.equal(seenOptions.numItems, 50, 'Clamp hydration to a bounded page');
const first = await call('following', null, 1);
assert.equal(first.isDone, false);
const second = await call('following', first.continueCursor, 1);
assert.equal(second.page[0].userId, 'mutual');
const empty = await call('following', second.continueCursor, 1);
assert.equal(empty.page.length, 0);
assert.equal(empty.isDone, false, 'A filtered empty page must retain the server continuation');
currentUser = 'quiet';
assert.equal((await call('following')).page.length, 0, 'No userId argument can expose someone else’s connections');
console.log('FastGym connection authorization, pagination, blocked-user and identity checks passed.');

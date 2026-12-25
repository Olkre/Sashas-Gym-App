const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { runInNewContext } = require('node:vm');
const { transformSync } = require('../web/node_modules/esbuild');

// Exercise the component's real initialization and message commit together:
// a valid selected ID alone does not prove that the first message is retained.
const source = readFileSync(require('node:path').join(__dirname, '../web/src/features/coach/CoachHome.tsx'), 'utf8');
const helpers = source.slice(source.indexOf('function newMessageId()'), source.indexOf('function formatResponseDuration'));
const initialization = source.slice(source.indexOf('  const [threads, setThreads]'), source.indexOf('  const isSending = sendingThreadIds'));
const commit = source.slice(source.indexOf('  function commitMessages('), source.indexOf('  function patchAssistant('));

for (const scenario of ['fresh', 'empty', 'invalid', 'unavailable', 'existing']) {
  test(`first guest message and response are retained with ${scenario} history`, () => {
    const stored = new Map();
    const key = 'sgym-coach-threads-v1.guest';
    if (scenario === 'empty') stored.set(key, '[]');
    if (scenario === 'invalid') stored.set(key, '[{}]');
    if (scenario === 'existing') stored.set(key, JSON.stringify([{ id: 'saved', title: 'New chat', messages: [] }]));
    let id = 0;
    const script = `
      const coachThreadsStoragePrefix = 'sgym-coach-threads-v1';
      const userKey = 'guest';
      ${helpers}
      ${initialization}
      let current = threads;
      function writeThreads(update) { current = update(current); }
      ${commit}
      commitMessages([{id:'question',role:'user',content:'Hello'}, {id:'answer',role:'assistant',content:'Hi'}], 'Hello');
      result = current.find(thread => thread.id === selectedThreadID)?.messages;
    `;
    const context = {
      crypto: { randomUUID: () => `id-${++id}` },
      window: { localStorage: {
        getItem: key => { if (scenario === 'unavailable') throw new Error('Storage denied'); return stored.get(key) ?? null; },
        setItem: (key, value) => stored.set(key, value),
      } },
      useState: initialize => [initialize(), () => {}],
    };
    runInNewContext(transformSync(script, { loader: 'ts' }).code, context);
    assert.equal(context.result?.length, 2, 'first exchange must belong to the selected chat');
    assert.equal(context.result[1].content, 'Hi');
  });
}

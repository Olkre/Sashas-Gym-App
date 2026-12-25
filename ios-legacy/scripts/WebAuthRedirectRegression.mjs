import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

// Run the actual configured auth redirect callback without loading auth keys.
const source = fs.readFileSync('convex/auth.ts', 'utf8');
const start = source.indexOf('    async redirect({ redirectTo }) {');
const end = source.indexOf('\n    },\n  },\n  providers:', start);
assert.ok(start >= 0 && end > start);
const callback = source.slice(start, end) + '\n    }';
function load(env) {
  return vm.runInNewContext(`({${callback}}).redirect`, { process: { env } });
}
const redirect = load({ SITE_URL: 'https://cheerful-egret-677.convex.site', WEB_SITE_URL: 'https://sgym.fyi/' });
assert.equal(await redirect({ redirectTo: 'https://sgym.fyi' }), 'https://sgym.fyi');
assert.equal(await redirect({ redirectTo: 'https://sgym.fyi/labs/agents' }), 'https://sgym.fyi/labs/agents');
assert.equal(await redirect({ redirectTo: 'https://cheerful-egret-677.convex.site/mcp/connect' }), 'https://cheerful-egret-677.convex.site/mcp/connect');
assert.equal(await redirect({ redirectTo: '/mcp/connect' }), 'https://cheerful-egret-677.convex.site/mcp/connect');
assert.equal(await redirect({ redirectTo: 'sgymapp://auth' }), 'sgymapp://auth');
const appRedirect = load({ SITE_URL: 'https://cheerful-egret-677.convex.site', WEB_SITE_URL: 'https://sgym.fyi/app/' });
for (const target of ['https://sgym.fyi/app', 'https://sgym.fyi/app/', 'https://sgym.fyi/app/labs/agents', 'https://sgym.fyi/app?code=123']) {
  assert.equal(await appRedirect({ redirectTo: target }), target);
}
for (const target of ['https://sgym.fyi', 'https://sgym.fyi/application', 'https://sgym.fyi/app.evil', 'https://sgym.fyi/labs/agents']) {
  await assert.rejects(() => appRedirect({ redirectTo: target }), /Invalid/);
}
for (const target of ['https://sgym.fyi.evil.test', 'https://sgym.fyi@evil.test', 'https://evil.test', 'http://sgym.fyi', 'http://127.0.0.1:5174']) {
  await assert.rejects(() => redirect({ redirectTo: target }), /Invalid/);
}
await assert.rejects(() => load({ SITE_URL: 'https://cheerful-egret-677.convex.site' })({ redirectTo: 'https://sgym.fyi' }), /Invalid/);
console.log('Web auth redirect regression passed: production web, existing MCP, mobile, and untrusted-origin rejection.');

import assert from 'node:assert/strict';
import { generateKeyPairSync, createSign } from 'node:crypto';

// Android "Sign in with Google" sends a Google ID token to the
// `google-id-token` Convex Auth provider. This checks the verifier rejects
// forged, foreign, expired and malformed tokens. Run from the repo root.
const { verifyGoogleIdToken, validateGoogleClaims } = await import('../../convex/googleIdToken.ts');

const WEB_CLIENT = 'web-client.apps.googleusercontent.com';
process.env.AUTH_GOOGLE_ID = WEB_CLIENT;
delete process.env.AUTH_GOOGLE_ID_TOKEN_AUDIENCES;

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const { privateKey: otherKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'kid-1', alg: 'RS256', use: 'sig' };

let fetches = 0;
globalThis.fetch = async (url) => {
  assert.equal(String(url), 'https://www.googleapis.com/oauth2/v3/certs');
  fetches += 1;
  return new Response(JSON.stringify({ keys: [jwk] }), {
    status: 200,
    headers: { 'cache-control': 'public, max-age=600' },
  });
};

const b64 = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
const now = Math.floor(Date.now() / 1000);
const baseClaims = {
  iss: 'https://accounts.google.com',
  aud: WEB_CLIENT,
  sub: '1234567890',
  email: 'Person@Example.com',
  email_verified: true,
  name: 'Person',
  iat: now,
  exp: now + 3600,
};
function sign(claims, { key = privateKey, kid = 'kid-1', alg = 'RS256' } = {}) {
  const head = `${b64({ alg, kid, typ: 'JWT' })}.${b64(claims)}`;
  const signature = createSign('RSA-SHA256').update(head).sign(key).toString('base64url');
  return `${head}.${signature}`;
}

// Valid token.
const claims = await verifyGoogleIdToken(sign(baseClaims));
assert.equal(claims.sub, '1234567890');
assert.equal(claims.email, 'Person@Example.com');
assert.equal(claims.emailVerified, true);
assert.equal(fetches, 1);

// Keys are cached between calls.
await verifyGoogleIdToken(sign(baseClaims));
assert.equal(fetches, 1);

// Forged signature, unknown key, wrong alg, malformed input.
await assert.rejects(verifyGoogleIdToken(sign(baseClaims, { key: otherKey })), /signature is invalid/);
await assert.rejects(verifyGoogleIdToken(sign(baseClaims, { kid: 'other' })), /unknown key/);
await assert.rejects(verifyGoogleIdToken(sign(baseClaims, { alg: 'none' })), /Unsupported/);
await assert.rejects(verifyGoogleIdToken('not-a-token'), /Malformed/);
const tampered = sign(baseClaims).split('.');
tampered[1] = b64({ ...baseClaims, sub: 'attacker' });
await assert.rejects(verifyGoogleIdToken(tampered.join('.')), /signature is invalid/);

// Claims: issuer, audience, expiry, subject.
await assert.rejects(verifyGoogleIdToken(sign({ ...baseClaims, aud: 'other-app' })), /different app/);
await assert.rejects(verifyGoogleIdToken(sign({ ...baseClaims, iss: 'https://evil.example' })), /wrong issuer/);
await assert.rejects(verifyGoogleIdToken(sign({ ...baseClaims, exp: now - 600 })), /expired/);
await assert.rejects(verifyGoogleIdToken(sign({ ...baseClaims, sub: '' })), /no subject/);
assert.throws(() => validateGoogleClaims({ ...baseClaims, iat: now + 600 }, [WEB_CLIENT], now), /not valid yet/);

// Unverified email is reported as such, so the account is not linked by email.
assert.equal(validateGoogleClaims({ ...baseClaims, email_verified: false }, [WEB_CLIENT], now).emailVerified, false);

// Extra audiences, and no audience configured at all.
process.env.AUTH_GOOGLE_ID_TOKEN_AUDIENCES = ' extra-client , ';
assert.equal((await verifyGoogleIdToken(sign({ ...baseClaims, aud: 'extra-client' }))).sub, '1234567890');
delete process.env.AUTH_GOOGLE_ID;
delete process.env.AUTH_GOOGLE_ID_TOKEN_AUDIENCES;
await assert.rejects(verifyGoogleIdToken(sign(baseClaims)), /not configured/);

console.log('GoogleIdTokenRegression passed');

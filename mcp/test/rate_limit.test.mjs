import test from 'node:test';
import assert from 'node:assert/strict';
import {
  AUTHORIZE_LIMITS,
  AUTHORIZE_WINDOW_SECONDS,
  hitFixedWindow,
  limitAuthorize,
} from '../worker/rate_limit.js';
import { handleConsent } from '../worker/consent.js';

function memoryKv() {
  const store = new Map();
  const puts = [];
  return {
    store,
    puts,
    async get(key) {
      return store.has(key) ? store.get(key) : null;
    },
    async put(key, value, options) {
      puts.push({ key, value, options });
      store.set(key, value);
    },
  };
}

// A fixed instant (ms) at the start of both a 600 s and a 900 s window, so
// tests can step through a window from its beginning.
const T0 = 1_800_000_000_000;

function authorizeRequest(method, ip, body) {
  const headers = new Headers();
  if (ip) headers.set('cf-connecting-ip', ip);
  const init = { method, headers };
  if (body) init.body = new URLSearchParams(body);
  return new Request('https://worker.example/authorize?client_id=x', init);
}

test('hitFixedWindow allows up to the limit, then refuses with the seconds left', async () => {
  const kv = memoryKv();
  const opts = { scope: 's', ip: '203.0.113.1', limit: 3, windowSeconds: 600 };
  for (let i = 0; i < 3; i++) {
    const result = await hitFixedWindow(kv, { ...opts, now: T0 + i * 1000 });
    assert.equal(result.allowed, true, `request ${i + 1} should be allowed`);
  }
  const refused = await hitFixedWindow(kv, { ...opts, now: T0 + 100_000 });
  assert.deepEqual(refused, { allowed: false, retryAfter: 500 });
});

test('hitFixedWindow stops writing once an IP is over budget', async () => {
  const kv = memoryKv();
  const opts = { scope: 's', ip: '203.0.113.1', limit: 2, windowSeconds: 600, now: T0 };
  await hitFixedWindow(kv, opts);
  await hitFixedWindow(kv, opts);
  const writes = kv.puts.length;
  for (let i = 0; i < 5; i++) await hitFixedWindow(kv, opts);
  assert.equal(kv.puts.length, writes);
});

test('hitFixedWindow resets in the next window and keeps IPs apart', async () => {
  const kv = memoryKv();
  const opts = { scope: 's', limit: 1, windowSeconds: 600 };
  assert.equal((await hitFixedWindow(kv, { ...opts, ip: 'a', now: T0 })).allowed, true);
  assert.equal((await hitFixedWindow(kv, { ...opts, ip: 'a', now: T0 + 1000 })).allowed, false);
  assert.equal((await hitFixedWindow(kv, { ...opts, ip: 'b', now: T0 + 1000 })).allowed, true);
  assert.equal((await hitFixedWindow(kv, { ...opts, ip: 'a', now: T0 + 600_000 })).allowed, true);
});

test('hitFixedWindow never asks KV for a TTL below its 60 second minimum', async () => {
  const kv = memoryKv();
  await hitFixedWindow(kv, { scope: 's', ip: 'a', limit: 5, windowSeconds: 600, now: T0 + 590_000 });
  assert.equal(kv.puts[0].options.expirationTtl, 60);
});

test('limitAuthorize returns 429 with Retry-After after the POST budget', async () => {
  const env = { OAUTH_KV: memoryKv() };
  for (let i = 0; i < AUTHORIZE_LIMITS.POST; i++) {
    assert.equal(await limitAuthorize(authorizeRequest('POST', '198.51.100.7'), env, T0), null);
  }
  const response = await limitAuthorize(authorizeRequest('POST', '198.51.100.7'), env, T0 + 60_000);
  assert.equal(response.status, 429);
  assert.equal(response.headers.get('retry-after'), String(AUTHORIZE_WINDOW_SECONDS - 60));
  assert.equal(response.headers.get('cache-control'), 'no-store');

  // GET has its own budget, and another IP is unaffected.
  assert.equal(await limitAuthorize(authorizeRequest('GET', '198.51.100.7'), env, T0), null);
  assert.equal(await limitAuthorize(authorizeRequest('POST', '198.51.100.8'), env, T0), null);
});

test('limitAuthorize applies the GET budget too', async () => {
  const env = { OAUTH_KV: memoryKv() };
  for (let i = 0; i < AUTHORIZE_LIMITS.GET; i++) {
    assert.equal(await limitAuthorize(authorizeRequest('GET', '198.51.100.9'), env, T0), null);
  }
  assert.equal((await limitAuthorize(authorizeRequest('GET', '198.51.100.9'), env, T0)).status, 429);
});

test('limitAuthorize ignores other methods', async () => {
  const env = { OAUTH_KV: memoryKv() };
  assert.equal(await limitAuthorize(authorizeRequest('PUT', '198.51.100.9'), env, T0), null);
  assert.equal(env.OAUTH_KV.puts.length, 0);
});

function fakeProvider() {
  const calls = [];
  return {
    calls,
    async parseAuthRequest() {
      calls.push('parse');
      return { redirectUri: 'https://client.example/cb', scope: ['circle'] };
    },
    async beginConsent() {
      calls.push('begin');
      return { handle: 'h', headers: new Headers() };
    },
    async approveConsent(request) {
      calls.push('approve');
      return { request: { scope: ['circle'] }, headers: new Headers() };
    },
    async completeAuthorization() {
      calls.push('complete');
      return { redirectTo: 'https://client.example/cb?code=c' };
    },
  };
}

test('handleConsent refuses an over-budget IP before touching the OAuth flow', async () => {
  const provider = fakeProvider();
  const env = { OAUTH_KV: memoryKv(), OAUTH_PROVIDER: provider, MCP_ACCESS_PASSWORD: 'right' };
  for (let i = 0; i < AUTHORIZE_LIMITS.POST; i++) {
    const response = await handleConsent(
      authorizeRequest('POST', '192.0.2.4', { password: 'wrong', handle: 'h' }),
      env,
    );
    assert.equal(response.status, 401);
  }
  provider.calls.length = 0;
  const response = await handleConsent(
    authorizeRequest('POST', '192.0.2.4', { password: 'right', handle: 'h' }),
    env,
  );
  assert.equal(response.status, 429);
  assert.ok(Number(response.headers.get('retry-after')) > 0);
  assert.deepEqual(provider.calls, []);
});

test('handleConsent still accepts the right password within budget', async () => {
  const provider = fakeProvider();
  const env = { OAUTH_KV: memoryKv(), OAUTH_PROVIDER: provider, MCP_ACCESS_PASSWORD: 'right' };
  const response = await handleConsent(
    authorizeRequest('POST', '192.0.2.5', { password: 'right', handle: 'h' }),
    env,
  );
  assert.equal(response.status, 302);
  assert.equal(response.headers.get('location'), 'https://client.example/cb?code=c');
});

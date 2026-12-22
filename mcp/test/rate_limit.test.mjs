import test from 'node:test';
import assert from 'node:assert/strict';
import { rateLimit } from '../worker/rate_limit.js';

function fakeKv() {
  const store = new Map();
  return {
    store,
    async get(key) {
      return store.get(key) ?? null;
    },
    async put(key, value) {
      store.set(key, value);
    },
  };
}

function request(method = 'POST', ip = '192.0.2.10') {
  return new Request('https://circle-mcp.example/authorize', {
    method,
    headers: { 'CF-Connecting-IP': ip },
  });
}

test('rateLimit blocks requests after the per-IP budget is exhausted', async () => {
  const env = { OAUTH_KV: fakeKv() };
  const now = 1699999980;

  const first = await rateLimit(request(), env, { limit: 2, now });
  const second = await rateLimit(request(), env, { limit: 2, now });
  const third = await rateLimit(request(), env, { limit: 2, now });

  assert.equal(first.allowed, true);
  assert.equal(second.allowed, true);
  assert.equal(third.allowed, false);
  assert.equal(third.remaining, 0);
  assert.equal(third.retryAfter, 60);
});

test('rateLimit keeps separate budgets per IP, method, and window', async () => {
  const env = { OAUTH_KV: fakeKv(), RATE_LIMIT_SECRET: 'test-secret' };
  const now = 1699999980;

  await rateLimit(request('POST', '192.0.2.1'), env, { limit: 1, now });
  assert.equal(
    (await rateLimit(request('POST', '192.0.2.1'), env, { limit: 1, now })).allowed,
    false,
  );
  assert.equal(
    (await rateLimit(request('POST', '192.0.2.2'), env, { limit: 1, now })).allowed,
    true,
  );
  assert.equal(
    (await rateLimit(request('GET', '192.0.2.1'), env, { limit: 1, now })).allowed,
    true,
  );
  assert.equal(
    (await rateLimit(request('POST', '192.0.2.1'), env, { limit: 1, now: now + 60 })).allowed,
    true,
  );
});

test('rateLimit fails open when OAUTH_KV is missing', async () => {
  const result = await rateLimit(request(), {}, { limit: 1 });
  assert.equal(result.allowed, true);
});

test('rateLimit keys KV counters by HMAC of the IP, not the raw address', async () => {
  const env = { OAUTH_KV: fakeKv(), RATE_LIMIT_SECRET: 'test-secret' };
  await rateLimit(request('POST', '192.0.2.10'), env, {
    limit: 1,
    now: 1699999980,
  });
  const keys = [...env.OAUTH_KV.store.keys()];
  assert.equal(keys.length, 1);
  assert.match(keys[0], /^ratelimit:authorize:POST:[0-9a-f]{32}:\d+$/);
  assert.equal(keys[0].includes('192.0.2.10'), false);
});

test('rateLimit uses CIRCLE_SYNC_TOKEN as fallback HMAC key', async () => {
  const env = { OAUTH_KV: fakeKv(), CIRCLE_SYNC_TOKEN: 'sync-secret' };
  await rateLimit(request('POST', '192.0.2.10'), env, {
    limit: 1,
    now: 1699999980,
  });
  const keys = [...env.OAUTH_KV.store.keys()];
  assert.equal(keys.length, 1);
  assert.match(keys[0], /^ratelimit:authorize:POST:[0-9a-f]{32}:\d+$/);
});

test('rateLimit uses a constant non-IP bucket when no secret is configured', async () => {
  const env = { OAUTH_KV: fakeKv() };
  await rateLimit(request('POST', '192.0.2.10'), env, {
    limit: 1,
    now: 1699999980,
  });
  const keys = [...env.OAUTH_KV.store.keys()];
  assert.equal(keys.length, 1);
  assert.match(keys[0], /^ratelimit:authorize:POST:unkeyed:\d+$/);
  assert.equal(keys[0].includes('192.0.2.10'), false);
});

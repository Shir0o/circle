import test from 'node:test';
import assert from 'node:assert/strict';
import { handleErase } from '../worker/erase.js';

function request(method, token) {
  const headers = {};
  if (token !== undefined) headers.authorization = `Bearer ${token}`;
  return new Request('https://circle-mcp.example/erase', { method, headers });
}

function fakeKv(initial = {}) {
  const store = new Map(Object.entries(initial));
  const deleted = [];
  return {
    store,
    deleted,
    async get(key) {
      return store.get(key) ?? null;
    },
    async put(key, value) {
      store.set(key, value);
    },
    async delete(key) {
      deleted.push(key);
      store.delete(key);
    },
  };
}

function fakeHelpers(grants) {
  const revoked = [];
  return {
    revoked,
    async listUserGrants(userId, options) {
      assert.equal(userId, 'circle-owner');
      if (!options?.cursor) return { items: grants.slice(0, 1), cursor: 'next' };
      return { items: grants.slice(1), cursor: undefined };
    },
    async revokeGrant(grantId, userId) {
      revoked.push([grantId, userId]);
    },
  };
}

test('handleErase rejects missing or wrong token and non-POST', async () => {
  const env = {
    CIRCLE_SYNC_TOKEN: 'sync-secret',
    OAUTH_PROVIDER: fakeHelpers([]),
    CIRCLE_DATA: fakeKv({ snapshot: '{}', requests: '[]' }),
  };

  assert.equal((await handleErase(request('POST'), env)).status, 401);
  assert.equal((await handleErase(request('POST', 'wrong'), env)).status, 401);
  assert.equal((await handleErase(request('GET', 'sync-secret'), env)).status, 405);
  assert.deepEqual(env.CIRCLE_DATA.deleted, []);
  assert.equal(env.OAUTH_PROVIDER.revoked.length, 0);
});

test('handleErase deletes the snapshot and queue and revokes every grant', async () => {
  const helpers = fakeHelpers([{ id: 'g1' }, { id: 'g2' }]);
  const kv = fakeKv({
    snapshot: '{"people":[]}',
    requests: '[]',
    other: 'kept',
  });
  const env = {
    CIRCLE_SYNC_TOKEN: 'sync-secret',
    OAUTH_PROVIDER: helpers,
    CIRCLE_DATA: kv,
  };

  const response = await handleErase(request('POST', 'sync-secret'), env);

  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true, revoked: 2 });
  assert.deepEqual(kv.deleted.sort(), ['requests', 'snapshot']);
  assert.deepEqual([...kv.store.keys()], ['other']);
  assert.deepEqual(helpers.revoked, [
    ['g1', 'circle-owner'],
    ['g2', 'circle-owner'],
  ]);
});

test('handleErase is idempotent when the keys and grants are already gone', async () => {
  const env = {
    CIRCLE_SYNC_TOKEN: 'sync-secret',
    OAUTH_PROVIDER: fakeHelpers([]),
    CIRCLE_DATA: fakeKv({}),
  };

  const response = await handleErase(request('POST', 'sync-secret'), env);

  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true, revoked: 0 });
});

test('handleErase fails closed without the OAuth provider and deletes nothing', async () => {
  const kv = fakeKv({ snapshot: '{}', requests: '[]' });
  const env = { CIRCLE_SYNC_TOKEN: 'sync-secret', CIRCLE_DATA: kv };

  const response = await handleErase(request('POST', 'sync-secret'), env);

  assert.equal(response.status, 503);
  assert.deepEqual(kv.deleted, []);
  assert.equal(await kv.get('snapshot'), '{}');
});

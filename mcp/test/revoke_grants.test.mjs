import test from 'node:test';
import assert from 'node:assert/strict';
import { handleRevokeGrants } from '../worker/revoke.js';

function request(method, token) {
  const headers = {};
  if (token !== undefined) headers.authorization = `Bearer ${token}`;
  return new Request('https://circle-mcp.example/revoke-grants', { method, headers });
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

test('handleRevokeGrants rejects missing or wrong token and non-POST', async () => {
  const env = { CIRCLE_SYNC_TOKEN: 'sync-secret', OAUTH_PROVIDER: fakeHelpers([]) };

  assert.equal((await handleRevokeGrants(request('POST'), env)).status, 401);
  assert.equal((await handleRevokeGrants(request('POST', 'wrong'), env)).status, 401);
  assert.equal((await handleRevokeGrants(request('GET', 'sync-secret'), env)).status, 405);
  assert.equal(env.OAUTH_PROVIDER.revoked.length, 0);
});

test('handleRevokeGrants revokes every grant across pages for the owner', async () => {
  const helpers = fakeHelpers([{ id: 'g1' }, { id: 'g2' }]);
  const env = { CIRCLE_SYNC_TOKEN: 'sync-secret', OAUTH_PROVIDER: helpers };

  const response = await handleRevokeGrants(request('POST', 'sync-secret'), env);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true, revoked: 2 });
  assert.deepEqual(helpers.revoked, [
    ['g1', 'circle-owner'],
    ['g2', 'circle-owner'],
  ]);
});

test('handleRevokeGrants fails closed without the OAuth provider', async () => {
  const env = { CIRCLE_SYNC_TOKEN: 'sync-secret' };
  const response = await handleRevokeGrants(request('POST', 'sync-secret'), env);
  assert.equal(response.status, 503);
});

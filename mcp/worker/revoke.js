import { hasSyncToken } from './auth.js';

function json(value, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });
}

/**
 * Revokes every OAuth grant and its tokens for the Circle owner, and returns
 * how many were revoked. Returns null when the OAuth provider is unavailable.
 */
export async function revokeAllGrants(env) {
  const helpers = env.OAUTH_PROVIDER;
  if (!helpers) return null;
  const owner = env.MCP_OWNER_ID || 'circle-owner';
  let revoked = 0;
  let cursor;
  do {
    const page = await helpers.listUserGrants(owner, cursor ? { cursor } : undefined);
    for (const grant of page.items) {
      await helpers.revokeGrant(grant.id, owner);
      revoked++;
    }
    cursor = page.cursor;
  } while (cursor);
  return revoked;
}

/**
 * Revokes every OAuth grant and its tokens for the Circle owner. Protected by
 * the app's CIRCLE_SYNC_TOKEN, so the same bearer that publishes snapshots can
 * also end AI client access. Rotating MCP_ACCESS_PASSWORD only stops new
 * authorizations; existing refresh tokens stay valid until revoked here or
 * expired.
 */
export async function handleRevokeGrants(request, env) {
  if (request.method !== 'POST') {
    return json({ error: 'POST only' }, 405);
  }
  if (!(await hasSyncToken(request, env))) {
    return json({ error: 'Unauthorized' }, 401);
  }
  const revoked = await revokeAllGrants(env);
  if (revoked === null) {
    return json({ error: 'OAuth provider unavailable' }, 503);
  }
  return json({ ok: true, revoked });
}

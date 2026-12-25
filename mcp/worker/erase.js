import { hasSyncToken } from './auth.js';
import { revokeAllGrants } from './revoke.js';

function json(value, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });
}

/**
 * Deletes everything the app published: the KV snapshot and queued changes,
 * plus every OAuth grant and its tokens. Protected by CIRCLE_SYNC_TOKEN, so
 * the app's Delete all local data can erase the cloud copy before clearing
 * its saved token. Safe to repeat.
 */
export async function handleErase(request, env) {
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
  await env.CIRCLE_DATA.delete('snapshot');
  await env.CIRCLE_DATA.delete('requests');
  return json({ ok: true, revoked });
}

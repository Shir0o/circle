// Per-IP fixed-window rate limit for /authorize, the only endpoint that takes
// the shared access password. Counters live in OAUTH_KV under a `ratelimit:`
// prefix the OAuth provider never reads, so no extra binding is needed.
//
// KV is eventually consistent, so the budget is approximate across Cloudflare
// locations; it bounds password guessing, it is not an exact quota. Once an IP
// is over budget it only reads its counter, so a flood costs no KV writes.

// Budgets per IP per window. POST is the password attempt, so it is tighter;
// GET only renders the form, but each one still mints a consent handle.
export const AUTHORIZE_LIMITS = {
  POST: 10,
  GET: 30,
};
export const AUTHORIZE_WINDOW_SECONDS = 15 * 60;

// KV refuses expirationTtl below 60 seconds.
const MIN_KV_TTL_SECONDS = 60;

/**
 * Counts one request for `ip` in the current window. Returns whether it is
 * allowed and how many seconds remain until the window resets.
 */
export async function hitFixedWindow(kv, { scope, ip, limit, windowSeconds, now = Date.now() }) {
  const nowSeconds = Math.floor(now / 1000);
  const windowStart = nowSeconds - (nowSeconds % windowSeconds);
  const retryAfter = windowStart + windowSeconds - nowSeconds;
  const key = `ratelimit:${scope}:${ip}:${windowStart}`;

  const count = Number.parseInt((await kv.get(key)) ?? '0', 10) || 0;
  if (count >= limit) return { allowed: false, retryAfter };

  await kv.put(key, String(count + 1), {
    expirationTtl: Math.max(MIN_KV_TTL_SECONDS, retryAfter),
  });
  return { allowed: true, retryAfter };
}

/**
 * Returns a 429 response when the caller's IP is over its /authorize budget
 * for this method, or null when the request may go ahead.
 */
export async function limitAuthorize(request, env, now = Date.now()) {
  const limit = AUTHORIZE_LIMITS[request.method];
  if (!limit) return null;
  const ip = request.headers.get('cf-connecting-ip') || 'unknown';
  const { allowed, retryAfter } = await hitFixedWindow(env.OAUTH_KV, {
    scope: `authorize:${request.method}`,
    ip,
    limit,
    windowSeconds: AUTHORIZE_WINDOW_SECONDS,
    now,
  });
  if (allowed) return null;
  return new Response('Too many attempts. Try again later.', {
    status: 429,
    headers: {
      'retry-after': String(retryAfter),
      'content-type': 'text/plain; charset=utf-8',
      'x-frame-options': 'DENY',
      'content-security-policy': "frame-ancestors 'none'",
      'cache-control': 'no-store',
    },
  });
}

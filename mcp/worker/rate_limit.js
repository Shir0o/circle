// Fixed-window, per-IP rate limiting for the public OAuth consent endpoint.
// Counters live in the existing OAUTH_KV namespace with a short TTL so a
// password guesser cannot flood /authorize or brute-force the access password.
// Keys use an HMAC of the client IP with a configured secret, or a constant
// non-IP bucket when no secret is configured, so raw addresses are not stored.
const DEFAULT_LIMIT = 10;
const DEFAULT_WINDOW_SECONDS = 60;

export async function rateLimit(request, env, options = {}) {
  const limit = options.limit ?? DEFAULT_LIMIT;
  const windowSeconds = options.windowSeconds ?? DEFAULT_WINDOW_SECONDS;
  const bucket = options.bucket ?? 'authorize';
  const now = options.now ?? Math.floor(Date.now() / 1000);
  const ipHash = await hashedIp(request, env);
  const windowStart = now - (now % windowSeconds);
  const retryAfter = windowStart + windowSeconds - now;
  const key = `ratelimit:${bucket}:${request.method}:${ipHash}:${windowStart}`;

  const kv = env?.OAUTH_KV;
  if (!kv) return { allowed: true, remaining: limit, retryAfter: 0 };

  let count = 0;
  try {
    const raw = await kv.get(key);
    count = Number.parseInt(raw ?? '0', 10);
    if (!Number.isFinite(count) || count < 0) count = 0;
  } catch {
    // An unavailable KV should not lock the owner out of connecting.
    return { allowed: true, remaining: limit, retryAfter: 0 };
  }

  if (count >= limit) {
    return { allowed: false, remaining: 0, retryAfter };
  }

  try {
    await kv.put(key, String(count + 1), {
      expirationTtl: Math.max(windowSeconds * 2, 60),
    });
  } catch {
    // Best-effort counting; still answer the request.
  }
  return { allowed: true, remaining: Math.max(0, limit - count - 1), retryAfter: 0 };
}

async function hashedIp(request, env) {
  const secret =
    (typeof env?.RATE_LIMIT_SECRET === 'string' && env.RATE_LIMIT_SECRET) ||
    (typeof env?.CIRCLE_SYNC_TOKEN === 'string' && env.CIRCLE_SYNC_TOKEN) ||
    null;
  if (!secret) return 'unkeyed';
  const ip = clientIp(request);
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = await crypto.subtle.sign('HMAC', key, encoder.encode(ip));
  return Array.from(new Uint8Array(digest).slice(0, 16), (b) =>
    b.toString(16).padStart(2, '0'),
  ).join('');
}

function clientIp(request) {
  const direct = request.headers.get('CF-Connecting-IP');
  if (direct) return direct.trim();
  const forwarded = request.headers.get('x-forwarded-for');
  if (forwarded) return forwarded.split(',')[0].trim();
  return 'unknown';
}

// Fixed-window, per-IP rate limiting for the public OAuth consent endpoint.
// Counters live in the existing OAUTH_KV namespace with a short TTL so a
// password guesser cannot flood /authorize or brute-force the access password.
const DEFAULT_LIMIT = 10;
const DEFAULT_WINDOW_SECONDS = 60;

export async function rateLimit(request, env, options = {}) {
  const limit = options.limit ?? DEFAULT_LIMIT;
  const windowSeconds = options.windowSeconds ?? DEFAULT_WINDOW_SECONDS;
  const bucket = options.bucket ?? 'authorize';
  const now = options.now ?? Math.floor(Date.now() / 1000);
  const ip = clientIp(request);
  const windowStart = now - (now % windowSeconds);
  const retryAfter = windowStart + windowSeconds - now;
  const key = `ratelimit:${bucket}:${request.method}:${ip}:${windowStart}`;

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

function clientIp(request) {
  const direct = request.headers.get('CF-Connecting-IP');
  if (direct) return direct.trim();
  const forwarded = request.headers.get('x-forwarded-for');
  if (forwarded) return forwarded.split(',')[0].trim();
  return 'unknown';
}

// Cloudflare Worker entry: OAuth 2.1 authorization server + MCP resource server
// for a read-only Circle people directory.
//
// Two ways in:
//   * Claude web / mobile / Desktop — OAuth with the consent screen (shared
//     access password), tokens refreshed automatically.
//   * Headless MCP clients (Claude Code, Antigravity) — static
//     `Authorization: Bearer <MCP_AUTH_TOKEN>` when that secret is set.
import OAuthProvider from '@cloudflare/workers-oauth-provider';
import { handleMcp } from './mcp.js';
import { handleConsent } from './consent.js';
import { rateLimit } from './rate_limit.js';
import { RESOURCE_NAME, publicUrl } from './config.js';

async function constantTimeMatches(provided, expected) {
  if (!expected || !provided) return false;
  const encoder = new TextEncoder();
  const [left, right] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(provided)),
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
  ]);
  const a = new Uint8Array(left);
  const b = new Uint8Array(right);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

function defaultHandler(origin) {
  return {
    async fetch(request, env) {
      const { pathname } = new URL(request.url);
      if (pathname === '/authorize') return handleAuthorize(request, env);
      if (pathname === '/healthz') return new Response('ok', { headers: { 'content-type': 'text/plain' } });
      if (pathname === '/sync') return handleSync(request, env);
      if (pathname === '/changes' || pathname === '/changes/ack') return handleChanges(request, env, pathname);
      if (pathname === '/') return landing(origin);
      return new Response('Not found', { status: 404 });
    },
  };
}

const apiHandler = {
  async fetch(request, env) {
    return handleMcp(request, env);
  },
};

function createProvider(origin) {
  const mcpResource = `${origin}/mcp`;
  return new OAuthProvider({
    apiRoute: '/mcp',
    apiHandler,
    defaultHandler: defaultHandler(origin),
    authorizeEndpoint: '/authorize',
    tokenEndpoint: '/token',
    clientRegistrationEndpoint: '/register',
    resourceMetadata: { resource: mcpResource, resource_name: RESOURCE_NAME },
    scopesSupported: ['circle'],
    accessTokenTTL: 60 * 60,
    refreshTokenTTL: 30 * 24 * 60 * 60,
    clientRegistrationTTL: 90 * 24 * 60 * 60,
    resolveExternalToken: async ({ token, env }) => {
      if (!(await constantTimeMatches(token, env.MCP_AUTH_TOKEN))) return null;
      return {
        props: { owner: env.MCP_OWNER_ID || 'circle-owner', source: 'bearer-token' },
        audience: mcpResource,
      };
    },
  });
}

// The origin comes from the MCP_PUBLIC_URL secret, which is only readable per
// request, so the provider is built on first use and reused per isolate.
let provider = null;
let providerOrigin = null;

export default {
  async fetch(request, env, ctx) {
    const origin = publicUrl(env);
    if (!origin) {
      // Fail closed: without the canonical origin there is no valid OAuth
      // resource, so nothing (MCP, OAuth, sync) is served.
      console.error(
        'Circle MCP is not configured: set the MCP_PUBLIC_URL secret to the ' +
          "Worker's https origin (for example https://circle-mcp.<subdomain>.workers.dev). " +
          'Refusing all requests until it is set.',
      );
      return new Response('Circle MCP is not configured.', {
        status: 503,
        headers: { 'content-type': 'text/plain' },
      });
    }
    if (!provider || providerOrigin !== origin) {
      provider = createProvider(origin);
      providerOrigin = origin;
    }
    return provider.fetch(request, env, ctx);
  },
};

export async function handleAuthorize(request, env) {
  const limit = request.method === 'POST' ? 10 : 60;
  const result = await rateLimit(request, env, { bucket: 'authorize', limit });
  if (!result.allowed) {
    return new Response('Too many requests. Try again later.', {
      status: 429,
      headers: {
        'content-type': 'text/plain; charset=utf-8',
        'retry-after': String(result.retryAfter),
        'cache-control': 'no-store',
      },
    });
  }
  return handleConsent(request, env);
}

function landing(origin) {
  const html = `<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${RESOURCE_NAME} · MCP</title>
<style>
  body { margin:0; min-height:100vh; display:grid; place-items:center; background:#0f1115; color:#e8eaf0;
         font:15px/1.6 ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; }
  main { max-width:34rem; padding:2.5rem; }
  h1 { font-size:1.35rem; letter-spacing:-0.01em; margin:0 0 .75rem; }
  p { color:#9aa2b1; margin:0 0 .75rem; }
  code { background:#1a1d24; padding:.1rem .35rem; border-radius:4px; font-size:.85em; }
</style>
</head>
<body><main>
  <h1>${RESOURCE_NAME} · MCP server</h1>
  <p>Search Circle and queue changes over the Model Context Protocol. Changes are applied in the Circle app.</p>
  <p>Connect it from Claude or Antigravity with <code>${origin}/mcp</code>.
     You will be asked for the access password.</p>
</main></body></html>`;
  return new Response(html, { headers: { 'content-type': 'text/html; charset=utf-8' } });
}


/**
 * The Circle app's publish endpoint. It is deliberately separate from MCP: the
 * app writes a whole snapshot, readers only ever read it. A static sync token
 * keeps the endpoint out of reach even if the Worker URL is public.
 */
async function handleSync(request, env) {
  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'access-control-allow-headers': 'authorization, content-type',
        'access-control-allow-methods': 'POST, OPTIONS',
      },
    });
  }
  if (request.method !== 'POST') {
    return json({ error: 'POST only' }, 405);
  }
  const auth = request.headers.get('authorization') || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7) : '';
  if (!(await constantTimeMatches(token, env.CIRCLE_SYNC_TOKEN))) {
    return json({ error: 'Unauthorized' }, 401);
  }
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON' }, 400);
  }
  const people = Array.isArray(body) ? body : body?.people;
  if (!Array.isArray(people) || people.length > 5000) {
    return json({ error: 'Expected { people: [...] } with at most 5000 people' }, 400);
  }
  if (JSON.stringify(people).length > 2_000_000) {
    return json({ error: 'Snapshot is too large' }, 413);
  }
  const snapshot = { people, updatedAt: new Date().toISOString() };
  await env.CIRCLE_DATA.put('snapshot', JSON.stringify(snapshot));
  return json({ ok: true, people: people.length, updatedAt: snapshot.updatedAt });
}


/**
 * The app's side of queued MCP writes. GET returns pending requests; POST
 * /changes/ack removes the ids the app applied. Only CIRCLE_SYNC_TOKEN can
 * reach either, so an MCP client still cannot touch the queue directly.
 */
async function handleChanges(request, env, pathname) {
  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'access-control-allow-headers': 'authorization, content-type',
        'access-control-allow-methods': 'GET, POST, OPTIONS',
      },
    });
  }
  const auth = request.headers.get('authorization') || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7) : '';
  if (!(await constantTimeMatches(token, env.CIRCLE_SYNC_TOKEN))) {
    return json({ error: 'Unauthorized' }, 401);
  }
  if (pathname === '/changes') {
    if (request.method !== 'GET') return json({ error: 'GET only' }, 405);
    return json({ requests: await readQueue(env) });
  }
  if (request.method !== 'POST') return json({ error: 'POST only' }, 405);
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON' }, 400);
  }
  const ids = Array.isArray(body?.ids) ? body.ids.filter((id) => typeof id === 'string') : [];
  if (!ids.length) return json({ error: 'Expected { ids: [...] }' }, 400);
  const remove = new Set(ids);
  const queue = await readQueue(env);
  const kept = queue.filter((request) => !remove.has(request.id));
  await env.CIRCLE_DATA.put('requests', JSON.stringify(kept));
  return json({ ok: true, removed: queue.length - kept.length, remaining: kept.length });
}

async function readQueue(env) {
  const raw = await env.CIRCLE_DATA.get('requests');
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function json(value, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
    },
  });
}

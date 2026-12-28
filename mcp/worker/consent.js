// Consent screen = the access-password gate.
//
// GET  /authorize renders the form bound to this browser by the provider's
//      consent handle (cookie + one-time handle, no CSRF token of our own).
// POST /authorize compares the password digest, then issues the authorization
//      code for the single owner account.
import { RESOURCE_NAME } from './config.js';

export async function handleConsent(request, env) {
  const helpers = env.OAUTH_PROVIDER;

  if (request.method === 'GET') {
    const authRequest = await helpers.parseAuthRequest(request);
    const consent = await helpers.beginConsent(authRequest);
    return form(authRequest, consent, null);
  }
  if (request.method !== 'POST') {
    return new Response('Method not allowed', {
      status: 405,
      headers: {
        allow: 'GET, POST',
        'x-frame-options': 'DENY',
        'content-security-policy':
          "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
        'x-content-type-options': 'nosniff',
        'referrer-policy': 'no-referrer',
        'strict-transport-security': 'max-age=31536000; includeSubDomains',
        'cache-control': 'no-store',
      },
    });
  }

  const body = await request.formData();
  const password = String(body.get('password') ?? '');
  const handle = String(body.get('handle') ?? '');
  const authRequest = await helpers.parseAuthRequest(request);

  if (!(await matches(env, password))) {
    // Mint a fresh handle so a stolen page cannot be replayed.
    const consent = await helpers.beginConsent(authRequest);
    return form(authRequest, consent, 'That password was not accepted.', 401);
  }

  const approved = await helpers.approveConsent(request, handle, { scope: authRequest.scope });
  const { redirectTo } = await helpers.completeAuthorization({
    request: approved.request,
    userId: env.MCP_OWNER_ID || 'circle-owner',
    metadata: { source: 'access-password' },
    scope: approved.request.scope,
    props: { owner: env.MCP_OWNER_ID || 'circle-owner' },
  });

  const headers = new Headers(approved.headers);
  headers.set('location', redirectTo);
  return new Response(null, { status: 302, headers });
}

async function matches(env, password) {
  const expected = env.MCP_ACCESS_PASSWORD;
  if (!expected || !password) return false;
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(password)),
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
  ]);
  const left = new Uint8Array(a);
  const right = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < left.length; i++) diff |= left[i] ^ right[i];
  return diff === 0;
}

function form(authRequest, consent, error, status = 200) {
  const client = hostnameOf(authRequest.redirectUri);
  const headers = new Headers(consent.headers);
  headers.set('content-type', 'text/html; charset=utf-8');
  headers.set('x-frame-options', 'DENY');
  headers.set(
    'content-security-policy',
    "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
  );
  headers.set('x-content-type-options', 'nosniff');
  headers.set('referrer-policy', 'no-referrer');
  headers.set(
    'strict-transport-security',
    'max-age=31536000; includeSubDomains',
  );
  headers.set('cache-control', 'no-store');
  return new Response(page(client, consent.handle, error), { status, headers });
}

function hostnameOf(uri) {
  try {
    return new URL(uri).hostname;
  } catch {
    return 'the requesting app';
  }
}

function esc(value) {
  return String(value).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

function page(client, handle, error) {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Connect Claude to ${esc(RESOURCE_NAME)}</title>
<style>
  :root { color-scheme: dark; }
  body { margin:0; min-height:100vh; display:grid; place-items:center; background:#0f1115; color:#e8eaf0;
         font:15px/1.6 ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; }
  main { width:min(24rem, calc(100vw - 3rem)); padding:2.25rem; background:#151821;
         border:1px solid #242938; border-radius:14px; }
  h1 { font-size:1.1rem; letter-spacing:-0.01em; margin:0 0 .35rem; }
  p { color:#9aa2b1; margin:0 0 1.25rem; font-size:.9rem; }
  label { display:block; font-size:.72rem; letter-spacing:.1em; text-transform:uppercase; color:#7d8595; margin-bottom:.4rem; }
  input[type=password] { width:100%; box-sizing:border-box; padding:.65rem .75rem; border-radius:8px;
         border:1px solid #2c3242; background:#0f1115; color:#e8eaf0; font:inherit; }
  input[type=password]:focus { outline:2px solid #5b8cff; outline-offset:1px; border-color:transparent; }
  .err { color:#ff9a9a; font-size:.85rem; margin:.75rem 0 0; }
  button { margin-top:1.25rem; width:100%; padding:.7rem 1rem; border:0; border-radius:8px;
         background:#5b8cff; color:#0b0d12; font:600 .9rem/1 inherit; cursor:pointer; }
  button:hover { background:#7aa2ff; }
  .fine { color:#69707f; font-size:.75rem; margin:1rem 0 0; }
</style>
</head>
<body>
<main>
  <h1>${esc(RESOURCE_NAME)}</h1>
  <p><strong>${esc(client)}</strong> wants to read your people and queue changes through ${esc(RESOURCE_NAME)}.</p>
  <form method="post">
    <input type="hidden" name="handle" value="${esc(handle)}">
    <label for="password">Access password</label>
    <input id="password" name="password" type="password" autocomplete="current-password" required autofocus>
    ${error ? `<p class="err">${esc(error)}</p>` : ''}
    <button type="submit">Allow access</button>
  </form>
  <p class="fine">Queued. The server can search, read, and queue changes; nothing is applied until you tap Apply AI changes in Circle.</p>
</main>
</body>
</html>`;
}

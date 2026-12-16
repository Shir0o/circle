export const RESOURCE_NAME = 'Circle people directory';

/**
 * The deployed origin, read from the `MCP_PUBLIC_URL` Worker secret so the
 * account's workers.dev subdomain stays out of this public repo. It must match
 * the origin clients connect to exactly: it is the RFC 9728 resource
 * identifier, and the OAuth provider refuses to serve discovery metadata when
 * the request origin disagrees.
 *
 * Returns the bare https origin (no trailing slash or path), or null when the
 * value is missing or not an https URL, so the Worker can fail closed.
 */
export function publicUrl(env) {
  const raw = typeof env?.MCP_PUBLIC_URL === 'string' ? env.MCP_PUBLIC_URL.trim() : '';
  if (!raw) return null;
  let url;
  try {
    url = new URL(raw);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:' || url.username || url.password) return null;
  if (url.pathname !== '/' || url.search || url.hash) return null;
  return url.origin;
}

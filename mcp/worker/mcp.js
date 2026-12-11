// MCP over Streamable HTTP, stateless: one server + transport per request.
// The published snapshot lives in Cloudflare KV; each request reads it so a
// fresh Circle publish is visible without redeploying the Worker.
import { Server } from '@modelcontextprotocol/sdk/server/index.js';
import { WebStandardStreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js';
import { CallToolRequestSchema, ListToolsRequestSchema } from '@modelcontextprotocol/sdk/types.js';
import { TOOLS, WRITE_TOOLS, createHandlers } from '../src/tools.mjs';

const SERVER_INFO = { name: 'circle', version: '1.0.0' };

async function loadSnapshot(env) {
  const raw = await env.CIRCLE_DATA.get('snapshot');
  if (!raw) return { people: [], updatedAt: null };
  try {
    const parsed = JSON.parse(raw);
    return {
      people: Array.isArray(parsed?.people) ? parsed.people : [],
      updatedAt: typeof parsed?.updatedAt === 'string' ? parsed.updatedAt : null,
    };
  } catch {
    return { people: [], updatedAt: null };
  }
}

export async function handleMcp(request, env) {
  // Stateless servers have no stream to offer on GET. Answering it with an SSE
  // stream that closes at once makes clients reconnect every second and burns
  // the daily request limit. 405 tells them not to open one (MCP spec).
  if (request.method !== 'POST') {
    return new Response('Method Not Allowed', { status: 405, headers: { allow: 'POST' } });
  }

  const snapshot = await loadSnapshot(env);
  const writeEnabled = String(env.MCP_WRITE_ENABLED ?? '').toLowerCase() === 'true';
  const handlers = createHandlers(snapshot, { env, writeEnabled });

  const server = new Server(SERVER_INFO, { capabilities: { tools: {} } });

  server.setRequestHandler(ListToolsRequestSchema, async () => ({
    tools: writeEnabled ? [...TOOLS, ...WRITE_TOOLS] : TOOLS,
  }));

  server.setRequestHandler(CallToolRequestSchema, async (req) => {
    const { name, arguments: args } = req.params;
    const handler = handlers[name];
    if (!handler) {
      return { content: [{ type: 'text', text: `Unknown tool: ${name}` }], isError: true };
    }
    try {
      return { content: [{ type: 'text', text: await handler(args || {}) }] };
    } catch (err) {
      return { content: [{ type: 'text', text: `Error: ${err.message}` }], isError: true };
    }
  });

  const transport = new WebStandardStreamableHTTPServerTransport({
    sessionIdGenerator: undefined,
    enableJsonResponse: true,
  });
  await server.connect(transport);

  try {
    return await transport.handleRequest(request);
  } finally {
    void server.close();
  }
}

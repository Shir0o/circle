import test from 'node:test';
import assert from 'node:assert/strict';
import { publicUrl } from '../worker/config.js';

test('publicUrl returns the https origin from MCP_PUBLIC_URL', () => {
  assert.equal(publicUrl({ MCP_PUBLIC_URL: 'https://circle-mcp.example.workers.dev' }), 'https://circle-mcp.example.workers.dev');
  assert.equal(publicUrl({ MCP_PUBLIC_URL: ' https://circle-mcp.example.workers.dev/ ' }), 'https://circle-mcp.example.workers.dev');
});

test('publicUrl fails closed when MCP_PUBLIC_URL is missing or invalid', () => {
  assert.equal(publicUrl(undefined), null);
  assert.equal(publicUrl({}), null);
  assert.equal(publicUrl({ MCP_PUBLIC_URL: '' }), null);
  assert.equal(publicUrl({ MCP_PUBLIC_URL: 'not a url' }), null);
  assert.equal(publicUrl({ MCP_PUBLIC_URL: 'http://circle-mcp.example.workers.dev' }), null);
  assert.equal(publicUrl({ MCP_PUBLIC_URL: 'https://circle-mcp.example.workers.dev/mcp' }), null);
  assert.equal(publicUrl({ MCP_PUBLIC_URL: 'https://user:pw@circle-mcp.example.workers.dev' }), null);
});

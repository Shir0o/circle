# Circle MCP

A read-only Cloudflare MCP server for the people in Circle. The app publishes a
snapshot; an AI app searches that snapshot through `https://circle-mcp.yilongwang05.workers.dev/mcp`.
The MCP side can never change Circle.

## How the pieces fit

```
Circle app  --POST /sync (Bearer CIRCLE_SYNC_TOKEN)-->  Cloudflare KV
                                                            |
AI app     --OAuth /mcp (read-only tools)--------------->  circle-mcp Worker
```

- **Backups** are local JSON and do not go through the Worker.
- **MCP publishing** is opt-in in Circle → Settings → *AI apps (MCP)*.
- The OAuth consent password (`MCP_ACCESS_PASSWORD`) is only for connecting an
  MCP client. It is not the sync token and is never stored in the app.

## Connect an MCP client

Use `https://circle-mcp.yilongwang05.workers.dev/mcp` and approve the consent
screen with the MCP access password. The server exposes four read-only tools:

| Tool | What it does |
| --- | --- |
| `search_people` | Search name, school, major, occupation, location, interests, dietary needs, or notes; optional life stage and limit. |
| `get_person` | One person by id, or a unique name. |
| `upcoming_birthdays` | Day-bearing birthdays in the next N days, nearest first; day-less birthdays listed separately. |
| `circle_overview` | Counts by life stage, birthdays this month, and top locations. |

A static `MCP_AUTH_TOKEN` is also accepted as `Authorization: Bearer ...` for
CLI/IDE smoke tests.

## Publish from Circle

1. In Circle, open **Settings** (the tune icon on Overview).
2. Paste the Worker URL and the `CIRCLE_SYNC_TOKEN` under **AI apps (MCP)**.
3. Tap **Publish now** after changes. The app sends one whole snapshot.

The sync endpoint is `POST /sync` with `{ "people": [...] }` (a bare array is
also accepted), protected by `Authorization: Bearer CIRCLE_SYNC_TOKEN`. It
stores one KV key, `snapshot`, so readers never see a half-written update.

## Deploy

```sh
cd mcp
npm install
npx wrangler secret put MCP_ACCESS_PASSWORD
npx wrangler secret put CIRCLE_SYNC_TOKEN
npx wrangler secret put MCP_AUTH_TOKEN   # optional
npx wrangler deploy
npm test
```

Bindings:

- `OAUTH_KV` — OAuth registrations and tokens.
- `CIRCLE_DATA` — the published people snapshot.
- `MCP_OWNER_ID=circle-owner`.

`wrangler.toml` contains namespace ids; keep secrets in Cloudflare, never in the
repo. For local development, create `mcp/.dev.vars` with the same three names
(ignored by Git).

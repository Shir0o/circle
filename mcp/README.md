# Circle MCP

A Cloudflare MCP server for the people in Circle. The app publishes a snapshot;
an AI app searches it and can **queue** changes, which Circle applies only after
the person taps **Apply AI changes**. MCP clients never edit Circle directly.

## How the pieces fit

```
Circle app  --POST /sync (Bearer CIRCLE_SYNC_TOKEN)-->  Cloudflare KV snapshot
     ^                                                      |
     |  GET /changes + POST /changes/ack                    |
     +---------------------- queue <--- OAuth /mcp --------+
                                    (read + queue tools)
```

- **Backups** are encrypted local files and do not go through the Worker.
- **MCP publishing** is opt-in in Circle → Settings → *AI apps (MCP)*.
- The OAuth consent password (`MCP_ACCESS_PASSWORD`) is only for connecting an
  MCP client. It is not the sync token and is never stored in the app.
- **Writes are reviewed**: MCP tools append to a queue; Circle only changes after
  the person taps Apply AI changes.

## Connect an MCP client

Use your Worker's URL plus `/mcp` (for example
`https://circle-mcp.<your-subdomain>.workers.dev/mcp`) and approve the consent
screen with the MCP access password. The server exposes read tools and, when `MCP_WRITE_ENABLED="true"`, write tools that queue changes:

| Tool | What it does |
| --- | --- |
| `search_people` | Search name, school, major, occupation, location, interests, dietary needs, or notes; optional life stage and limit. |
| `get_person` | One person by id, or a unique name. |
| `upcoming_birthdays` | Day-bearing birthdays in the next N days, nearest first; day-less birthdays listed separately. |
| `circle_overview` | Counts by life stage, birthdays this month, and top locations. |
| `add_person` | Queue a new person. |
| `add_people` | Queue up to 100 new people with one storage write (use for imports). |
| `update_person` | Queue field changes for an existing id. |
| `delete_person` | Queue deletion of an existing id. |
| `list_pending_changes` | Show what is waiting for Circle. |

`/authorize` is rate limited per client IP with short fixed windows in
`OAUTH_KV` (10 POST password attempts and 60 GET requests per minute) and
answers `429 Too Many Requests` with `Retry-After` when the budget is spent.

## Revoke MCP access and delete the cloud copy

Rotating `MCP_ACCESS_PASSWORD` stops new authorizations but does not revoke
OAuth grants and refresh tokens already issued (refresh tokens last 30 days).
Revoke every existing grant and token for the owner with the app's sync token:

```sh
curl -X POST https://circle-mcp.<your-subdomain>.workers.dev/revoke-grants \
  -H "Authorization: Bearer $CIRCLE_SYNC_TOKEN"
```

It answers `{"ok":true,"revoked":N}`.

`POST /erase` with the same bearer deletes the KV `snapshot` and `requests`
keys and revokes every grant in one call, answering `{"ok":true,"revoked":N}`.
Circle's **Delete all local data** calls it first when an MCP server with a
sync token is set up, so the cloud copy and AI app access are removed before
the device's keys and token are cleared. If the Worker cannot be reached,
nothing is deleted locally. Deleting the Worker or its KV namespaces also
removes grants and the published snapshot.

A static `MCP_AUTH_TOKEN` is also accepted as `Authorization: Bearer ...` for
CLI/IDE smoke tests.

Writes are a queue, not direct edits: the Worker stores requests under the KV
key `requests`; Circle's Settings → AI apps (MCP) → **Apply AI changes** fetches
`/changes`, applies valid requests, republishes the snapshot, then acknowledges
the applied ids. If the connection drops, the app tries again twice; if that
fails too, the next check finishes the sync without applying anything twice.
Requests with missing ids or an empty name stay queued
and are reported as skipped.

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
npx wrangler secret put MCP_PUBLIC_URL   # https://circle-mcp.<your-subdomain>.workers.dev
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

`MCP_PUBLIC_URL` is the Worker's https origin, with no path or trailing slash.
It is the OAuth resource identifier, so it must match the URL clients connect
to exactly. It is kept out of the repo so the account's workers.dev subdomain
is not public. Until it is set, the Worker answers every request with 503 and
logs why.

`wrangler.toml` contains namespace ids; keep secrets in Cloudflare, never in the
repo. For local development, create `mcp/.dev.vars` with the same names
(ignored by Git); set `MCP_PUBLIC_URL=https://localhost:8787` there and run
`npx wrangler dev --local-protocol https`.

# Notice at Collection

Circle collects the people you add — name, optional life stage (which may
indicate a minor), optional birthday, optional age in years (stored as an
estimated birth year derived from the current year minus that age, plus an
optional estimate flag), and any optional details you enter such as school,
occupation, location, interests, dietary needs, and notes — solely to display
and organize your personal directory on your device. Circle does not sell data
or use analytics.

Local data and the optional MCP sync token are encrypted at rest with a key
in the platform secure store where one is available; otherwise (and on the
web) the key is kept in the app's own storage, and the app says so. If you enable MCP sync, a snapshot is sent over
HTTPS to the Cloudflare-hosted Worker and is readable by the AI client you
connect and authorize. Estimated birth years and estimate flags may be
included in that published MCP snapshot. For rate limiting on the Worker's
`/authorize` endpoint, the Worker processes a short-lived one-way hash of your
IP address and keeps it in Cloudflare KV for 60–120 seconds; raw IP addresses
are not stored. Backups are exported encrypted with a passphrase you choose.

You can review, correct, export, delete one person, or delete all local data in
the app under Settings → Privacy & data. Circle does not sell your personal
information or share it for cross-context behavioral advertising. Life stage
(which may indicate a minor) is treated as sensitive personal information and
used only to display and organize your circle, never to infer characteristics.
Circle has no analytics or cross-site tracking, so Do Not Track and Global
Privacy Control signals have nothing to opt out of and do not change how the
app works. This notice is shown before you add a person and in Settings →
Privacy & data. For the full policy, rights, retention, children's privacy, and
contact details, see [PRIVACY.md](../PRIVACY.md).

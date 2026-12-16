# Privacy Policy

Circle is a personal directory you keep on your own device. It has no
accounts, no analytics, no ads and no tracking, and it does not sell or share
personal information. This page explains what Circle stores, where it goes,
and how to remove it.

## Notice at collection

| What | Why | Where it goes | How long |
| --- | --- | --- | --- |
| The people you add: a name, and anything else you choose to enter (life stage, birthday, school, year, major, grade, occupation, location, interests, dietary needs, how you know them, notes) | To show your directory, birthdays and overview | Your device only, unless you publish to AI apps (below) | Until you delete the person, clear the app's data or uninstall |
| AI apps settings: the MCP Worker URL, the sync token and when you last published | To publish to the Worker you set up | Your device only | Until you change them, clear the app's data or uninstall |
| When you last saved a backup | To show it in Settings | Your device only | Until you clear the app's data or uninstall |

People you add can include children and teens (the *Kids* and *Teens* life
stages). Enter only what you need. Circle is not directed to children and does
not collect information from the person using it.

## On your device

Circle saves your people and settings in the app's private storage
(`shared_preferences`), which other apps cannot read. Circle does not yet add
its own encryption on top of that storage; that work is tracked in
[issue #82](https://github.com/Shir0o/circle/issues/82).

On Android, if device backup is turned on, Android may include Circle's app
data in that backup under your Google account's settings.

The app bundles its fonts and makes no network requests unless you use AI apps.

## Backups

**Save a backup** (Settings → *Export & backup*) writes a readable JSON file of all your people to a place you
pick. Anyone with the file can read it, so keep it somewhere safe. Circle does
not upload backups anywhere.

## AI apps (MCP), optional

Nothing leaves your device until you enter a sync token (and, if needed, the
MCP server URL) in Settings → *AI apps (MCP)* and tap **Publish** or **Apply
AI changes**. Then:

- Circle sends **all** your people, with every field above, over HTTPS to the
  Cloudflare Worker at that URL. The Worker keeps one snapshot in Cloudflare
  Workers KV and replaces it each time you publish.
- MCP clients you connect to that Worker (for example Claude) can read the
  snapshot and queue changes. Those AI services handle what they read under
  their own terms and privacy policies.
- Queued changes wait in the Worker until you apply them in Circle, which then
  removes them from the queue.
- The Worker's request logs (Cloudflare Workers observability) and its sign-in
  rate limit see the IP address of whoever connects; the rate-limit counter
  expires within 15 minutes.

Whoever deploys the Worker runs it and controls that copy. If you deploy your
own, you are that operator. See [`mcp/README.md`](mcp/README.md).

## Your choices and rights

Your data stays with you, so you can act on it directly:

- **See and export**: every person is visible in the app; **Save a backup**
  exports them all.
- **Correct**: edit any person.
- **Delete**: delete a person from their profile. To remove everything, clear
  Circle's app data or uninstall it, and delete any backup files you saved.
- **AI apps**: delete people in Circle and publish again to replace the
  Worker's snapshot, or remove the snapshot in the Worker's KV namespace.
  Without a sync token, Circle cannot publish.

## Contact

Questions about this policy: open an issue on this repository. Security
problems: use GitHub's private vulnerability reporting (see
[`SECURITY.md`](SECURITY.md)).

## Changes

Changes to this policy are made in this file, and its history is public in the
repository.

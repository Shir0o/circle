# Circle Privacy Policy & Notice at Collection

**Effective date:** December 31, 2026

Circle is a local-first personal directory app for keeping track of the people
in your circle and their birthdays. This policy explains what Circle stores,
why, how it is protected, when it leaves your device, and the choices you have.
It applies to the Circle app and to the optional Cloudflare-hosted MCP Worker
in this repository.

## Notice at Collection

When you add a person to Circle, you may enter:

- name (required);
- life stage (Kids, Teens, College, or Adult — this can indicate that a
  person is a minor);
- optional birthday (full date, month and year, or none);
- optional age in years — when you enter an age instead of a birthday,
  Circle derives and stores an estimated birth year (the current year minus
  that age) and an optional estimate flag;
- optional details you choose to enter, such as school, grade, major,
  occupation, location, interests, dietary needs, how you know them, and
  free-form notes.

Circle collects this information only from you, only when you enter it, and
uses it only to display and organize your circle. Circle does not sell your
information and does not share it for cross-context behavioral advertising,
does not show advertising, and includes no analytics or tracking SDKs. This
notice is shown before you add a person in the app and under **Settings →
Privacy & data → Privacy policy & notice**.

The estimated birth year and estimate flag are stored with your circle and may
be included in published MCP snapshots. To rate-limit the MCP Worker's
`/authorize` endpoint, the Worker also processes a one-way hash of the client
IP address (keyed with a Worker secret where configured) and keeps only the
hashed value and a counter in Cloudflare KV for 60–120 seconds; raw IP
addresses are not stored there.

## Where data is stored and how it is protected

- **On your device:** your circle is encrypted at rest with AES-256-GCM. The
  encryption key is kept in the platform secure store (Keychain, Keystore,
  libsecret, or Windows credential store). The optional MCP sync token is
  encrypted the same way. Where Circle cannot use a secure store (for example
  Linux without a running keyring) and on the web (where the browser keeps
  the key in its own site storage), the key is kept in the app's own storage
  next to your data. That only keeps your circle from casual view; the app's
  **Privacy & data** screen says when this applies to your device.
- **If the key cannot be read:** Circle does not change or replace your
  saved circle, and does not switch it to another key. It shows a recovery
  screen with **Try again**, **Start fresh** and **Delete all local data**.
  Start fresh sets the locked circle aside on the device (it is not deleted)
  and starts empty or from a backup file (passphrase-encrypted, or an older
  unencrypted one); a new key is made only then. If a key on the device later
  opens a set-aside copy, Circle offers it back under **Settings → Recovered
  data**; copies no key opens are listed as such.
- **Android backup:** Circle's app data is excluded from Android cloud backup
  and device-to-device transfer, because its key stays in the phone's
  Keystore and cannot travel with it. To move your circle to a new phone, save
  a passphrase backup and restore it there.
- **Backups you export:** backup files are encrypted with a passphrase you
  choose using PBKDF2-HMAC-SHA256 key derivation and AES-256-GCM. Circle does
  not store your backup passphrase; a lost passphrase cannot be recovered.
  Older plaintext backups remain restorable for compatibility.
- **Optional MCP sync:** if you add a sync token and tap **Publish now**,
  Circle sends a snapshot of your circle over HTTPS to the Cloudflare-hosted
  MCP Worker configured in Settings. That snapshot is stored in Cloudflare KV
  and can be read — or have changes queued — by an AI app you connect and
  authorize (for example Claude or another MCP client). Queued changes are not
  applied until you tap **Apply AI changes** in Circle. The sync token is sent
  only to that server and is stored encrypted on your device.

## Sharing

Circle does not share your data with third parties except:

- with Cloudflare, which hosts the optional MCP Worker and stores its KV data,
  when you choose to publish;
- with an AI connector or MCP client you explicitly connect and authorize,
  which can read the published snapshot and queue changes through the Worker;
- when required by law or to protect the security and rights of users.

No data is sold or shared for cross-context behavioral advertising.

## Retention and deletion

Local data stays on your device until you delete it. You can:

- edit or delete any person from their profile — when MCP sync is set up and
  you have published a snapshot, Circle also updates your published cloud
  snapshot after the change; if that update fails, the app tells you and you
  can retry with **Publish now**;
- delete all local data under **Settings → Privacy & data → Delete all local
  data** (also on the recovery screen), which removes everyone in your
  circle, any locked or set-aside copies of it, the keys that encrypt them,
  and the saved MCP endpoint and sync token from the device. When an MCP
  server is set up with a sync token, it first deletes the published cloud
  snapshot and queued changes from the Worker's KV storage and revokes every
  connected AI app's OAuth grant, using the token saved on the device;
- export an encrypted copy of your circle before deleting it.

To stop publishing snapshots from this device without deleting local data,
clear the saved MCP credentials in Circle (the sync token field under
**Settings → AI apps (MCP)**, then **Publish now** or **Check**). Clearing the
token stops further publishes from this device, but it does not delete a
snapshot already stored in Cloudflare KV or revoke AI app grants already
issued. To delete the published cloud copy and revoke connected AI apps
without deleting this device's data, tap **Delete published cloud copy** under
**Settings → AI apps (MCP)**. You can also do either directly by sending an
authenticated `POST /erase` or `POST /revoke-grants` request to the Worker with
your `CIRCLE_SYNC_TOKEN`, or by removing the Worker deployment or deleting its
KV namespaces. Rotating `MCP_ACCESS_PASSWORD` stops new authorizations but does
not revoke tokens already issued; rotating `CIRCLE_SYNC_TOKEN` stops the app
publishing but existing OAuth grants remain until revoked or they expire.
Encrypted backup files you saved outside the app remain wherever you stored
them until you delete them. If the MCP server cannot be reached, Delete all
local data reports that nothing was deleted so you can retry. Cloudflare KV
retains a published snapshot until it is overwritten or deleted as above.

## Your rights

Depending on where you live — including under the California Online Privacy
Protection Act (CalOPPA) and the California Consumer Privacy Act as amended by
the CPRA — you may have the right to know, access, correct, delete, and obtain
a portable copy of your personal information, and to non-discrimination for
exercising those rights. Because Circle is local-first, you can exercise
access, correction, portability (encrypted export), and deletion directly in
the app. To make a request or ask a question, use the contact method below.

**No sale or sharing.** Circle does not sell personal information and does not
share it for cross-context behavioral advertising.

**Sensitive personal information.** Life stage may indicate that a person is a
minor and is treated as sensitive personal information. Circle uses it only to
display and organize your circle and does not use it to infer characteristics
about anyone. Circle does not collect account credentials, precise geolocation,
or health data except what you choose to type into optional free-form fields.

**Do Not Track and Global Privacy Control.** Circle has no analytics,
advertising, or cross-site tracking, so it does not collect personal
information across third-party websites over time. Because Circle does not sell
or share personal information, there is nothing to opt out of through Do Not
Track (DNT) or Global Privacy Control (GPC) signals, and Circle does not change
its behavior based on them.

## Children's privacy

Circle may record life-stage information about minors that you, a parent or
guardian, or someone who knows them chooses to enter. Circle is not directed
to children under 13, does not knowingly collect personal information directly
from children under 13, and does not require an account. Do not enter more
information about a minor than you need, and delete it if you no longer need
it. If you believe a child's information was entered without appropriate
consent, contact us to have it removed.

## Security

Circle uses transport encryption (HTTPS) for MCP sync, authenticated Worker
endpoints, rate limiting on the OAuth consent endpoint, and at-rest encryption
for local data and backups. No method of storage or transmission is perfectly
secure; protect your device lock, backup passphrases, and MCP secrets.

## Changes

We may update this policy as Circle changes. Material changes will be reflected
in this file in the repository and in the in-app notice, with a new effective
date.

## Contact

Open an issue at <https://github.com/Shir0o/circle/issues> or use private
vulnerability reporting in the repository's **Security** tab for sensitive
requests.

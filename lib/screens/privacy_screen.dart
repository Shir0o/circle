import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/circle_crypto.dart';
import '../theme/design_tokens.dart';

/// In-app notice at collection and summary of the published privacy policy.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static const String policyUrl =
      'https://github.com/Shir0o/circle/blob/main/PRIVACY.md';

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.bg,
      appBar: AppBar(
        backgroundColor: tokens.bg,
        foregroundColor: tokens.text,
        elevation: 0,
        title: Text(
          'Privacy & data',
          style: GoogleFonts.nunito(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: tokens.text,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _card(
            tokens,
            title: 'Notice at Collection',
            body:
                'Circle stores the people you add on this device: name, life '
                'stage (which may indicate a person is a minor), optional '
                'birthday, optional age in years (stored as an estimated '
                'birth year — current year minus age — plus an optional '
                'estimate flag), and details you choose to enter such as '
                'school, occupation, location, interests, dietary needs, how '
                'you know them, and notes. Estimated birth years and estimate '
                'flags may be included in published MCP snapshots.\n\n'
                'Your circle is encrypted at rest on this device with a key '
                'kept in the platform secure store where one is available. '
                'Circle does not sell data, show ads, or use analytics or '
                'tracking.\n\n'
                'For rate limiting on the MCP Worker’s /authorize endpoint, '
                'the Worker processes a short-lived one-way hash of your IP '
                'address and stores it in Cloudflare KV for 60–120 seconds; '
                'raw IP addresses are not stored.',
          ),
          FutureBuilder<bool>(
            future: SecureCircleKeyStore.keyKeptInAppStorage(),
            builder: (context, snapshot) {
              if (snapshot.data != true) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _card(
                  tokens,
                  title: 'Not fully protected on this device',
                  body: kIsWeb
                      ? 'In a browser, the key that encrypts your circle is '
                            'kept in this site’s storage, next to your data. '
                            'That keeps your circle from casual view only: '
                            'anyone who can read this browser’s site data can '
                            'unlock it. Keep a passphrase backup.'
                      : 'This device’s secure key store is not available to '
                            'Circle, so the encryption key is kept in the '
                            'app’s own storage, next to your data. That keeps '
                            'your circle from casual view only: anyone who can '
                            'read Circle’s app files can unlock it. Protect '
                            'this device with a lock and keep a passphrase '
                            'backup.',
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          _card(
            tokens,
            title: 'AI apps & MCP sync',
            body:
                'Publishing is off until you add a sync token in Settings. '
                'When you publish, Circle sends a snapshot of your circle over '
                'HTTPS to the Cloudflare-hosted MCP Worker, where it can be '
                'read or have changes queued by an AI app (such as Claude or '
                'another MCP client) that you connect and authorize. The sync '
                'token is stored encrypted on this device. Editing or deleting '
                'a person updates your published copy when MCP is set up and '
                'you have published a snapshot. To '
                'stop this device from publishing further snapshots, clear the '
                'Sync token field under Settings → AI apps (MCP), then tap '
                'Publish now or Check to save it. Clearing the token does not '
                'delete your last published snapshot or revoke connected AI '
                'apps. To delete the published cloud copy and revoke connected '
                'AI apps without deleting this device’s data, tap Delete '
                'published cloud copy under Settings → AI apps (MCP). Delete '
                'all local data under Settings → Privacy & data also deletes '
                'your published cloud copy and revokes connected AI apps: when '
                'an MCP server is set up, it first calls the Worker with your '
                'sync token to delete the published snapshot and queued '
                'changes and revoke every OAuth grant, then clears this '
                'device. If the MCP server cannot be reached, nothing is '
                'deleted. You can also do this yourself by calling the '
                'Worker’s POST /erase or POST /revoke-grants endpoint with '
                'your CIRCLE_SYNC_TOKEN, or by deleting the Worker deployment '
                'or its KV namespaces. Rotating Worker secrets does not '
                'revoke existing OAuth grants (rotating MCP_ACCESS_PASSWORD '
                'only stops new authorizations; rotating CIRCLE_SYNC_TOKEN '
                'stops publishing).',
          ),
          const SizedBox(height: 14),
          _card(
            tokens,
            title: 'Your choices & rights',
            body:
                'You can review and correct any person in Circle, export an '
                'encrypted backup under Settings, delete one person from their '
                'profile, or delete all local data under Settings → Privacy & '
                'data. Deleting one person removes them from this device and, '
                'when MCP is set up and a snapshot was published, updates your '
                'published cloud copy; if '
                'that update fails, Circle tells you and you can tap Publish '
                'now under Settings → AI apps (MCP). Deleting all local data '
                'removes the local circle and saved MCP credentials from this '
                'device; when an MCP server is set up, it also deletes the '
                'published cloud copy and revokes connected AI apps. Backups '
                'you created remain where you saved them.\n\n'
                'These choices support access, portability, correction, and '
                'deletion rights under California privacy laws (CalOPPA and '
                'CCPA/CPRA) and similar consumer privacy regimes.',
          ),
          const SizedBox(height: 14),
          _card(
            tokens,
            title: 'California privacy disclosures',
            body:
                'Circle does not sell your personal information or share it '
                'for cross-context behavioral advertising.\n\n'
                'Life stage, which may indicate that a person is a minor, is '
                'treated as sensitive personal information and used only to '
                'display and organize your circle — never to infer '
                'characteristics.\n\n'
                'Circle has no analytics or cross-site tracking, so it does '
                'not collect information across third-party sites over time. '
                'Because it does not sell or share data, Do Not Track and '
                'Global Privacy Control signals have nothing to opt out of '
                'and do not change how the app works.',
          ),
          const SizedBox(height: 14),
          _card(
            tokens,
            title: 'Policy & contact',
            selectableBody: true,
            body:
                'Read the full published policy, including retention, '
                'security, children’s privacy, and how to submit a request:\n\n'
                '$policyUrl\n\n'
                'For privacy requests, open an issue or use private reporting '
                'in the repository’s Security tab.',
          ),
        ],
      ),
    );
  }

  Widget _card(
    DesignTokens tokens, {
    required String title,
    required String body,
    bool selectableBody = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.nunito(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: tokens.text,
            ),
          ),
          const SizedBox(height: 6),
          if (selectableBody)
            SelectableText(
              body,
              style: GoogleFonts.nunito(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            )
          else
            Text(
              body,
              style: GoogleFonts.nunito(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
        ],
      ),
    );
  }
}

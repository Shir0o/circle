import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/people_provider.dart';
import '../services/circle_backup.dart';
import '../services/circle_mcp.dart';
import '../theme/design_tokens.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _lastBackupKey = 'circle_last_backup';
  final _url = TextEditingController(text: defaultCircleMcpUrl);
  final _token = TextEditingController();
  final _publisher = CircleMcpPublisher();
  bool _busy = false;
  DateTime? _lastBackup;
  DateTime? _lastPublished;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await CircleMcpStore.read();
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _url.text = settings.url;
      _token.text = settings.token;
      _lastBackup = DateTime.tryParse(prefs.getString(_lastBackupKey) ?? '');
      _lastPublished = null;
    });
    final published = await CircleMcpStore.lastPublished();
    if (mounted) setState(() => _lastPublished = published);
  }

  @override
  void dispose() {
    _publisher.close();
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _saveMcpSettings() => CircleMcpStore.write(url: _url.text, token: _token.text);

  Future<void> _backup() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      final saved = await CircleBackupFiles.save(provider.people);
      if (!saved) return;
      final now = DateTime.now();
      await (await SharedPreferences.getInstance()).setString(_lastBackupKey, now.toIso8601String());
      if (mounted) setState(() => _lastBackup = now);
      messenger.showSnackBar(SnackBar(content: Text('Saved ${CircleBackupFiles.fileName(now)}')));
    } on Exception {
      messenger.showSnackBar(const SnackBar(content: Text('Could not save the backup.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      final people = await CircleBackupFiles.pick();
      if (people == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore this backup?'),
          content: Text(
            'This replaces the ${provider.people.length} people on this device with ${people.length} from the backup.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
          ],
        ),
      );
      if (confirmed != true) return;
      await provider.replacePeople(people);
      messenger.showSnackBar(SnackBar(content: Text('Restored ${people.length} people.')));
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Exception {
      messenger.showSnackBar(const SnackBar(content: Text('Could not read that backup.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      await _saveMcpSettings();
      final settings = CircleMcpSettings(url: _url.text, token: _token.text);
      final result = await _publisher.publish(settings: settings, people: provider.people);
      await CircleMcpStore.markPublished(result.publishedAt);
      if (!mounted) return;
      setState(() => _lastPublished = result.publishedAt);
      messenger.showSnackBar(
        SnackBar(content: Text('Published ${result.people} people to MCP.')),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
          'Settings',
          style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w900, color: tokens.text),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          _section(
            tokens,
            title: 'Export & backup',
            children: [
              _actionRow(
                tokens,
                title: 'Save a backup',
                subtitle: _lastBackup == null ? 'A JSON file of everyone in your circle' : 'Last backup: ${_shortDate(_lastBackup!)}',
                action: 'Save',
                onTap: _busy ? null : _backup,
              ),
              _actionRow(
                tokens,
                title: 'Restore from a backup',
                subtitle: 'Replace this device’s circle with a saved file',
                action: 'Choose file',
                onTap: _busy ? null : _restore,
              ),
            ],
          ),
          const SizedBox(height: 18),
          _section(
            tokens,
            title: 'AI apps (MCP)',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  'Publish a read-only copy of your circle so an AI app can search it. The copy is protected by the MCP access password; this app only sends a snapshot.',
                  style: GoogleFonts.nunito(fontSize: 13, height: 1.45, fontWeight: FontWeight.w600, color: tokens.muted),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: TextField(
                  controller: _url,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'MCP server URL',
                    hintText: defaultCircleMcpUrl,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TextField(
                  controller: _token,
                  obscureText: true,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Sync token',
                    helperText: 'The token saved as CIRCLE_SYNC_TOKEN, not the MCP password.',
                  ),
                ),
              ),
              _actionRow(
                tokens,
                title: 'Publish now',
                subtitle: _lastPublished == null ? 'No snapshot published yet' : 'Last published ${_shortDate(_lastPublished!)}',
                action: 'Publish',
                onTap: _busy ? null : _publish,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Text(
                  'Connect an AI app to ${_url.text.trim().replaceFirst(RegExp(r'/+$'), '')}/mcp and approve it with the MCP access password.',
                  style: GoogleFonts.nunito(fontSize: 12, height: 1.4, fontWeight: FontWeight.w600, color: tokens.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(DesignTokens tokens, {required String title, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 0.6, color: tokens.muted),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.border),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _actionRow(
    DesignTokens tokens, {
    required String title,
    required String subtitle,
    required String action,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.nunito(fontSize: 14.5, fontWeight: FontWeight.w800, color: tokens.text)),
                const SizedBox(height: 2),
                Text(subtitle, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w600, color: tokens.muted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: tokens.accentDeep,
              textStyle: GoogleFonts.nunito(fontSize: 12.5, fontWeight: FontWeight.w900),
            ),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  String _shortDate(DateTime date) => '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

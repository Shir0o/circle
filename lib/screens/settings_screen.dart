import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/people_provider.dart';
import '../services/circle_backup.dart';
import '../services/circle_mcp.dart';
import '../theme/design_tokens.dart';
import 'local_data_actions.dart';
import 'privacy_screen.dart';
import 'recovered_copies.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _lastBackupKey = lastBackupPref;
  final _url = TextEditingController(text: defaultCircleMcpUrl);
  final _token = TextEditingController();
  final _publisher = CircleMcpPublisher();
  bool _busy = false;
  bool _tokenUnreadable = false;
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
      _tokenUnreadable = settings.tokenUnreadable;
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

  Future<void> _saveMcpSettings() =>
      CircleMcpStore.write(url: _url.text, token: _token.text);

  Future<void> _backup() async {
    if (_busy) return;
    final passphrase = await _askPassphrase(
      title: 'Encrypt this backup',
      confirm: true,
    );
    if (passphrase == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      final saved = await CircleBackupFiles.save(
        provider.people,
        passphrase: passphrase,
      );
      if (!saved) return;
      final now = DateTime.now();
      await (await SharedPreferences.getInstance()).setString(
        _lastBackupKey,
        now.toIso8601String(),
      );
      if (mounted) setState(() => _lastBackup = now);
      messenger.showSnackBar(
        SnackBar(content: Text('Saved ${CircleBackupFiles.fileName(now)}')),
      );
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the backup.')),
      );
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
      final source = await CircleBackupFiles.pickSource();
      if (source == null || !mounted) return;
      String? passphrase;
      if (CircleBackup.isEncrypted(source)) {
        passphrase = await _askPassphrase(
          title: 'Unlock this backup',
          confirm: false,
        );
        if (passphrase == null || !mounted) return;
      }
      final people = await CircleBackup.decode(source, passphrase: passphrase);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore this backup?'),
          content: Text(
            'This replaces the ${provider.people.length} people on this device with ${people.length} from the backup.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await provider.replacePeople(people);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${people.length} people.')),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not read that backup.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassphrase({
    required String title,
    required bool confirm,
  }) async {
    final passphrase = TextEditingController();
    final repeated = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'The passphrase encrypts this backup file and is never stored. '
                'Without it the backup cannot be restored.',
              ),
              TextField(
                controller: passphrase,
                obscureText: true,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Passphrase'),
              ),
              if (confirm)
                TextField(
                  controller: repeated,
                  obscureText: true,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Repeat passphrase',
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = passphrase.text;
                if (value.trim().length < 8) {
                  setDialogState(() => error = 'Use at least 8 characters.');
                  return;
                }
                if (confirm && value != repeated.text) {
                  setDialogState(() => error = 'The passphrases do not match.');
                  return;
                }
                Navigator.pop(context, value);
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    passphrase.dispose();
    repeated.dispose();
    return result;
  }

  Future<void> _deleteAllData() async {
    if (_busy) return;
    final confirmed = await confirmDeleteAllLocalData(context);
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      final outcome = await deleteAllLocalData(provider);
      if (!mounted) return;
      _url.text = defaultCircleMcpUrl;
      _token.text = '';
      setState(() {
        _tokenUnreadable = false;
        _lastBackup = null;
        _lastPublished = null;
      });
      messenger.showSnackBar(
        SnackBar(content: Text(deleteAllMessage(outcome))),
      );
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete local data.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pullChanges() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<PeopleProvider>();
    try {
      await _saveMcpSettings();
      final settings = CircleMcpSettings(url: _url.text, token: _token.text);
      final changes = await _publisher.fetchChanges(settings);
      if (!mounted) return;
      if (changes.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('No changes are waiting from AI apps.')),
        );
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Apply AI changes?'),
          content: Text(
            '${changes.length} queued ${changes.length == 1 ? 'change' : 'changes'} will edit this device’s circle. '
            'Your local people are kept; only the listed changes are applied.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final result = await provider.applyMcpChanges(changes);
      if (result.appliedIds.isNotEmpty) {
        await _publisher.ackChanges(settings, result.appliedIds);
      }
      if (result.applied > 0) {
        final published = await _publisher.publish(
          settings: settings,
          people: provider.people,
        );
        await CircleMcpStore.markPublished(published.publishedAt);
        if (mounted) setState(() => _lastPublished = published.publishedAt);
      }
      final skipped = result.skipped > 0
          ? ' ${result.skipped} left queued.'
          : '';
      messenger.showSnackBar(
        SnackBar(content: Text('Applied ${result.applied} changes.$skipped')),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Exception catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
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
      final result = await _publisher.publish(
        settings: settings,
        people: provider.people,
      );
      await CircleMcpStore.markPublished(result.publishedAt);
      if (!mounted) return;
      setState(() => _lastPublished = result.publishedAt);
      messenger.showSnackBar(
        SnackBar(content: Text('Published ${result.people} people to MCP.')),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Exception catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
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
          _section(
            tokens,
            title: 'Export & backup',
            children: [
              _actionRow(
                tokens,
                title: 'Save a backup',
                subtitle: _lastBackup == null
                    ? 'An encrypted file of everyone in your circle'
                    : 'Last backup: ${_shortDate(_lastBackup!)}',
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
          if (context.select<PeopleProvider, bool>(
            (p) => p.recoverableCopies.isNotEmpty || p.unopenableCopies > 0,
          )) ...[
            const SizedBox(height: 18),
            _section(
              tokens,
              title: 'Recovered data',
              children: const [RecoveredCopies()],
            ),
          ],
          const SizedBox(height: 18),
          _section(
            tokens,
            title: 'Privacy & data',
            children: [
              _actionRow(
                tokens,
                title: 'Privacy policy & notice',
                subtitle: 'How Circle stores, shares, and deletes your data',
                action: 'View',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrivacyScreen(),
                  ),
                ),
              ),
              _actionRow(
                tokens,
                title: 'Export my data',
                subtitle: 'Save an encrypted copy of your circle',
                action: 'Export',
                onTap: _busy ? null : _backup,
              ),
              _actionRow(
                tokens,
                title: 'Delete all local data',
                subtitle:
                    'Remove everyone, saved copies, keys and MCP credentials',
                action: 'Delete',
                onTap: _busy ? null : _deleteAllData,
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
                  'Publish a copy of your circle so an AI app can search it. AI apps can queue changes, but nothing is applied until you tap Apply AI changes here. The server is protected by the MCP access password.',
                  style: GoogleFonts.nunito(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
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
                    hintText: circleMcpUrlHint,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TextField(
                  controller: _token,
                  obscureText: true,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Sync token',
                    helperText: _tokenUnreadable
                        ? 'The saved token could not be read after the '
                              'encryption key changed. Enter it again.'
                        : 'The token saved as CIRCLE_SYNC_TOKEN, not the MCP password.',
                    helperMaxLines: 2,
                  ),
                ),
              ),
              _actionRow(
                tokens,
                title: 'Apply AI changes',
                subtitle: 'Review and apply changes queued by an MCP app',
                action: 'Check',
                onTap: _busy ? null : _pullChanges,
              ),
              _actionRow(
                tokens,
                title: 'Publish now',
                subtitle: _lastPublished == null
                    ? 'No snapshot published yet'
                    : 'Last published ${_shortDate(_lastPublished!)}',
                action: 'Publish',
                onTap: _busy ? null : _publish,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Text(
                  'Connect an AI app to ${CircleMcpPublisher.normalizeBaseUrl(_url.text)}/mcp and approve it with the MCP access password.',
                  style: GoogleFonts.nunito(
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(
    DesignTokens tokens, {
    required String title,
    required List<Widget> children,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: GoogleFonts.nunito(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: tokens.muted,
            ),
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
                Text(
                  title,
                  style: GoogleFonts.nunito(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.nunito(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: tokens.accentDeep,
              textStyle: GoogleFonts.nunito(
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  String _shortDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

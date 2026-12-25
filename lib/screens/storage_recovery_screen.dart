import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../models/person.dart';
import '../providers/people_provider.dart';
import '../services/circle_backup.dart';
import '../services/circle_mcp.dart';
import '../theme/design_tokens.dart';
import 'local_data_actions.dart';
import 'recovered_copies.dart';

/// Shown instead of the app when the saved circle is encrypted but cannot be
/// opened. "Try again" re-reads it; "Start fresh" sets it aside (kept) before
/// starting empty or from a backup; "Delete all local data" is the one action
/// here that removes it, after confirmation.
class StorageRecoveryScreen extends StatefulWidget {
  const StorageRecoveryScreen({
    super.key,
    this.pickBackup,
    this.createPublisher = CircleMcpPublisher.new,
  });

  /// Picks a backup file's contents; defaults to the system file picker.
  final Future<String?> Function()? pickBackup;

  /// Makes the connection for the cloud erase, when an MCP server is set up.
  final CircleMcpPublisher Function() createPublisher;

  @override
  State<StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

enum _FreshChoice { empty, backup }

class _StorageRecoveryScreenState extends State<StorageRecoveryScreen> {
  bool _busy = false;

  static String _explain(CircleStorageProblem? problem) {
    switch (problem) {
      case CircleStorageProblem.keyMissing:
        return 'No key on this device opens your saved circle. This can '
            'happen when the app’s data is restored or moved without its '
            'key.';
      case CircleStorageProblem.keyUnreadable:
        return 'This device’s secure key store did not answer, so Circle '
            'could not read the key. Try again in a moment; if it keeps '
            'happening, restarting the device may help.';
      case CircleStorageProblem.cannotDecrypt:
      case null:
        return 'Your saved circle is damaged, so its key cannot decrypt it.';
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tryAgain() => _run(() async {
    final provider = context.read<PeopleProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await provider.retryUnlock();
    if (provider.isLocked) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Still locked. Your data is unchanged.')),
      );
    }
  });

  Future<void> _startFresh() async {
    final choice = await showDialog<_FreshChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start fresh?'),
        content: const Text(
          'Circle sets your locked circle aside on this device (it is kept, '
          'not deleted) and starts again, empty or from a backup file. If a '
          'key on this device opens the set-aside copy later, Circle offers '
          'it back under Settings → Recovered data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _FreshChoice.backup),
            child: const Text('Restore a backup'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _FreshChoice.empty),
            child: const Text('Start empty'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final provider = context.read<PeopleProvider>();
    if (choice == _FreshChoice.empty) {
      final messenger = ScaffoldMessenger.of(context);
      await _run(() async {
        try {
          await provider.startFresh();
        } on Object {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Could not start fresh. Nothing was changed.'),
            ),
          );
        }
      });
      return;
    }
    await _run(() async {
      final messenger = ScaffoldMessenger.of(context);
      // Read the backup first: the locked circle is only set aside once the
      // backup has been opened.
      final List<Person> people;
      try {
        final source =
            await (widget.pickBackup ?? CircleBackupFiles.pickSource)();
        if (source == null || !mounted) return;
        String? passphrase;
        if (CircleBackup.isEncrypted(source)) {
          passphrase = await _askPassphrase();
          if (passphrase == null || !mounted) return;
        }
        people = await CircleBackup.decode(source, passphrase: passphrase);
      } on Exception {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not read that backup.')),
        );
        return;
      }
      try {
        await provider.startFresh(restore: people);
      } on Object {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save the backup here. Your locked circle was left '
              'as it was.',
            ),
          ),
        );
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${people.length} people.')),
      );
    });
  }

  Future<void> _deleteAll() async {
    if (!await confirmDeleteAllLocalData(context) || !mounted) return;
    final provider = context.read<PeopleProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final publisher = widget.createPublisher();
    await _run(() async {
      try {
        final result = await deleteAllLocalData(provider, publisher: publisher);
        if (result.outcome != DeleteAllOutcome.done) {
          messenger.showSnackBar(
            SnackBar(content: Text(deleteAllMessage(result))),
          );
        }
      } on Object {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not delete all local data.')),
        );
      } finally {
        publisher.close();
      }
    });
  }

  Future<String?> _askPassphrase() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unlock this backup'),
        content: TextField(
          controller: controller,
          obscureText: true,
          autocorrect: false,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Passphrase'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final provider = context.watch<PeopleProvider>();
    final problem = provider.storageProblem;
    final hasCopies =
        provider.recoverableCopies.isNotEmpty || provider.unopenableCopies > 0;
    return Scaffold(
      backgroundColor: tokens.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            Icon(Icons.lock_outline, size: 40, color: tokens.accent),
            const SizedBox(height: 16),
            Text(
              'Circle can’t open your data',
              style: GoogleFonts.nunito(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: tokens.text,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '${_explain(problem)}\n\nCircle has not changed your saved '
              'circle: it stays on this device, locked.',
              style: GoogleFonts.nunito(
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _tryAgain,
              child: const Text('Try again'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : _startFresh,
              child: const Text('Start fresh…'),
            ),
            TextButton(
              onPressed: _busy ? null : _deleteAll,
              child: Text(
                'Delete all local data…',
                style: TextStyle(color: tokens.danger),
              ),
            ),
            if (hasCopies) ...[
              const SizedBox(height: 16),
              const RecoveredCopies(),
            ],
          ],
        ),
      ),
    );
  }
}

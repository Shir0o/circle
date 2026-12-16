import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../models/person.dart';
import '../providers/people_provider.dart';
import '../services/circle_backup.dart';
import '../theme/design_tokens.dart';

/// Shown instead of the app when the saved circle is encrypted but cannot be
/// opened. Nothing here deletes the locked data: "Try again" re-reads it, and
/// "Start fresh" sets it aside before starting empty or from a backup.
class StorageRecoveryScreen extends StatefulWidget {
  const StorageRecoveryScreen({super.key, this.pickBackup});

  /// Picks a backup file's contents; defaults to the system file picker.
  final Future<String?> Function()? pickBackup;

  @override
  State<StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

enum _FreshChoice { empty, backup }

class _StorageRecoveryScreenState extends State<StorageRecoveryScreen> {
  bool _busy = false;

  static String _explain(CircleStorageProblem? problem) {
    switch (problem) {
      case CircleStorageProblem.keyMissing:
        return 'The key that unlocks your circle is no longer on this device. '
            'This can happen after the app is restored or moved to a new '
            'phone.';
      case CircleStorageProblem.keyUnreadable:
        return 'This device’s secure key store did not answer. Restarting '
            'the device often helps.';
      case CircleStorageProblem.cannotDecrypt:
      case null:
        return 'The key on this device does not unlock your saved circle.';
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
          'Circle will set your locked circle aside on this device (it is not '
          'deleted) and start again. If you have a backup, you can restore it '
          'now.',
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
      await _run(provider.startFresh);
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
      await provider.startFresh(restore: people);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${people.length} people.')),
      );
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
    final problem = context.watch<PeopleProvider>().storageProblem;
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
              '${_explain(problem)}\n\nYour circle is still saved on this '
              'device, locked. Nothing has been deleted or replaced.',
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
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/people_provider.dart';
import '../services/circle_crypto.dart';
import '../services/circle_mcp.dart';

/// When the last backup was saved, shown in Settings.
const String lastBackupPref = 'circle_last_backup';

/// Asks before deleting all local data. Returns true when confirmed.
Future<bool> confirmDeleteAllLocalData(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete all local data?'),
      content: const Text(
        'This removes from this device everyone in your circle, any locked '
        'or set-aside copies of it, the keys that encrypt them, the saved MCP '
        'server URL and sync token, and local settings. If an MCP server is '
        'set up with a sync token, it first deletes your published cloud copy '
        'and revokes connected AI apps. Backup files you saved elsewhere are '
        'not touched. It cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// What Delete all local data could not finish.
enum DeleteAllOutcome {
  /// Everything was removed.
  done,

  /// Everything else was removed, but the device key store could not be read
  /// or cleared, so encryption keys may remain there. They open nothing once
  /// the data is gone; deleting again later removes them.
  keysRemain,

  /// Nothing was deleted: the published cloud copy could not be erased.
  cloudFailed,
}

/// What Delete all local data did.
class DeleteAllResult {
  const DeleteAllResult(
    this.outcome, {
    this.cloudErased = false,
    this.cloudProblem,
  });

  final DeleteAllOutcome outcome;

  /// Whether the published cloud copy was deleted and AI app access revoked.
  final bool cloudErased;

  /// The plain reason the cloud erase failed, when [outcome] is
  /// [DeleteAllOutcome.cloudFailed].
  final String? cloudProblem;
}

/// Deletes the circle, its copies and keys, the MCP settings and the
/// last-backup marker from this device. When the MCP server is configured,
/// first erases the published cloud copy and revokes AI app grants using the
/// saved sync token; if that fails, or a saved token cannot be read, nothing
/// local is deleted. Every local step runs even when the key store cannot be
/// cleared; that is reported as [DeleteAllOutcome.keysRemain].
Future<DeleteAllResult> deleteAllLocalData(
  PeopleProvider provider, {
  CircleMcpPublisher? publisher,
}) async {
  final settings = await CircleMcpStore.read();
  var cloudErased = false;
  if (settings.isConfigured) {
    final remote = publisher ?? CircleMcpPublisher();
    try {
      await remote.eraseRemote(settings);
      cloudErased = true;
    } on CircleMcpException catch (error) {
      return DeleteAllResult(
        DeleteAllOutcome.cloudFailed,
        cloudProblem: error.message,
      );
    } on FormatException {
      return const DeleteAllResult(
        DeleteAllOutcome.cloudFailed,
        cloudProblem: 'The saved sync token cannot be sent.',
      );
    } finally {
      if (publisher == null) remote.close();
    }
  } else if (settings.tokenUnreadable && settings.url.trim().isNotEmpty) {
    return const DeleteAllResult(
      DeleteAllOutcome.cloudFailed,
      cloudProblem:
          'The saved sync token could not be read. Enter it again under '
          'AI apps (MCP) and try again.',
    );
  }
  var outcome = DeleteAllOutcome.done;
  try {
    await provider.clearAll();
  } on CircleKeyUnavailable {
    outcome = DeleteAllOutcome.keysRemain;
  }
  await CircleMcpStore.clear();
  await (await SharedPreferences.getInstance()).remove(lastBackupPref);
  return DeleteAllResult(outcome, cloudErased: cloudErased);
}

/// The message shown after Delete all local data.
String deleteAllMessage(DeleteAllResult result) {
  switch (result.outcome) {
    case DeleteAllOutcome.cloudFailed:
      final problem = result.cloudProblem ?? 'The MCP server did not answer.';
      final sentence = problem.endsWith('.') ? problem : '$problem.';
      return 'No local data was deleted. Could not delete your published '
          'cloud copy or revoke AI app access. $sentence To delete only this '
          'device’s data instead, clear the Sync token under AI apps (MCP) '
          'and save it, then try again.';
    case DeleteAllOutcome.done:
      return result.cloudErased
          ? 'Deleted all local Circle data, your published cloud copy, and AI '
                'app access.'
          : 'Deleted all local Circle data.';
    case DeleteAllOutcome.keysRemain:
      final base =
          'Deleted your circle and settings, but this device’s key store '
          'could not be read, so Circle’s encryption keys may still be there. '
          'They open nothing now. Try Delete all again later to remove them.';
      return result.cloudErased
          ? '$base Your published cloud copy was deleted and AI app access '
                'revoked.'
          : base;
  }
}

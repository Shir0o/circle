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
        'server URL and sync token, and local settings. Backup files you saved '
        'elsewhere are not touched. It does not remove any previously '
        'published cloud MCP snapshot or revoke connected AI OAuth grants. It '
        'cannot be undone.',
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
}

/// Deletes the circle, its copies and keys, the MCP settings and the
/// last-backup marker from this device. Every step runs even when the key
/// store cannot be cleared; that is reported as [DeleteAllOutcome.keysRemain].
Future<DeleteAllOutcome> deleteAllLocalData(PeopleProvider provider) async {
  var outcome = DeleteAllOutcome.done;
  try {
    await provider.clearAll();
  } on CircleKeyUnavailable {
    outcome = DeleteAllOutcome.keysRemain;
  }
  await CircleMcpStore.clear();
  await (await SharedPreferences.getInstance()).remove(lastBackupPref);
  return outcome;
}

/// The message shown after Delete all local data.
String deleteAllMessage(DeleteAllOutcome outcome) => switch (outcome) {
  DeleteAllOutcome.done => 'Deleted all local Circle data.',
  DeleteAllOutcome.keysRemain =>
    'Deleted your circle and settings, but this device’s key store could '
        'not be read, so Circle’s encryption keys may still be there. They '
        'open nothing now. Try Delete all again later to remove them.',
};

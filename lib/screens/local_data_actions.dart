import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/people_provider.dart';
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
        'or set-aside copies of it, the keys that encrypt them, and the saved '
        'MCP server URL and sync token. Backup files you saved elsewhere are '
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

/// Deletes the circle, its copies and keys, the MCP settings and the
/// last-backup marker from this device.
Future<void> deleteAllLocalData(PeopleProvider provider) async {
  await provider.clearAll();
  await CircleMcpStore.clear();
  await (await SharedPreferences.getInstance()).remove(lastBackupPref);
}

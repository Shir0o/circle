import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/people_provider.dart';
import '../theme/design_tokens.dart';

/// Lists earlier copies of the circle that a key on this device opens (set
/// aside by Start fresh, or kept by an earlier version), with Restore and,
/// when the circle is open, Merge. Copies no key opens are counted plainly.
class RecoveredCopies extends StatefulWidget {
  const RecoveredCopies({super.key});

  @override
  State<RecoveredCopies> createState() => _RecoveredCopiesState();
}

class _RecoveredCopiesState extends State<RecoveredCopies> {
  bool _busy = false;

  static String _people(int n) => n == 1 ? '1 person' : '$n people';

  static String _mergeSummary(MergePlan plan) {
    final added = plan.add.length;
    final parts = [
      if (added == 0)
        'Everyone in this copy is already in your circle, so nobody is added.'
      else
        'This adds ${_people(added)} from this copy to your circle.',
      if (plan.renumbered > 0)
        '${plan.renumbered == 1 ? '1 of them has' : '${plan.renumbered} of them have'} '
            'the same ID as someone different in your circle, so they are '
            'added as a separate person.',
      if (plan.identical > 0)
        '${_people(plan.identical)} already in your circle '
            '${plan.identical == 1 ? 'is' : 'are'} not added twice.',
      'People already in your circle keep their current details. The copy is '
          'then removed.',
    ];
    return parts.join(' ');
  }

  Future<void> _act(
    RecoverableCircle copy, {
    required bool merge,
    required bool locked,
    required int current,
  }) async {
    final provider = context.read<PeopleProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final plan = provider.planMerge(copy);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(merge ? 'Merge this copy?' : 'Restore this copy?'),
        content: Text(
          merge
              ? _mergeSummary(plan)
              : locked
              ? 'Your locked circle is set aside on this device (kept, not '
                    'deleted) and replaced with the ${_people(copy.people.length)} '
                    'in this copy. The copy is then removed.'
              : 'Your current circle of ${_people(current)} is set aside on '
                    'this device (kept, not deleted, and listed here) and '
                    'replaced with the ${_people(copy.people.length)} in this '
                    'copy. The copy is then removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(merge ? 'Merge' : 'Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (merge) {
        final done = await provider.mergeCopy(copy);
        final added = done.add.length;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              added == 0
                  ? 'Everyone in that copy is already in your circle.'
                  : 'Added ${_people(added)}.',
            ),
          ),
        );
      } else {
        await provider.restoreCopy(copy);
        messenger.showSnackBar(
          SnackBar(content: Text('Restored ${_people(copy.people.length)}.')),
        );
      }
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('That did not work. Nothing was changed.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final provider = context.watch<PeopleProvider>();
    final locked = provider.isLocked;
    final unopenable = provider.unopenableCopies;
    final style = GoogleFonts.nunito(
      fontSize: 13,
      height: 1.45,
      fontWeight: FontWeight.w600,
      color: tokens.muted,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final copy in provider.recoverableCopies) ...[
            Text(
              'A saved copy of your circle with '
              '${_people(copy.people.length)} can be opened.',
              style: style,
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _act(
                          copy,
                          merge: false,
                          locked: locked,
                          current: provider.people.length,
                        ),
                  child: const Text('Restore'),
                ),
                if (!locked)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _act(
                            copy,
                            merge: true,
                            locked: locked,
                            current: provider.people.length,
                          ),
                    child: const Text('Merge'),
                  ),
              ],
            ),
          ],
          if (unopenable > 0)
            Text(
              unopenable == 1
                  ? 'One saved copy of your circle can’t be opened with any '
                        'key on this device.'
                  : '$unopenable saved copies of your circle can’t be opened '
                        'with any key on this device.',
              style: style,
            ),
        ],
      ),
    );
  }
}

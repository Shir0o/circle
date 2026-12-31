import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../models/person.dart';
import '../models/quick_add.dart';
import '../providers/people_provider.dart';
import '../theme/design_tokens.dart';
import 'form_screen.dart';
import 'privacy_screen.dart';

/// Opens quick add: one line such as
/// `Mario from Santa Ana, Leo @ Costco - talked about NACT`.
Future<void> showQuickAddSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.tokens.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const QuickAddSheet(),
  );
}

class QuickAddSheet extends StatefulWidget {
  const QuickAddSheet({super.key});

  @override
  State<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<QuickAddSheet> {
  final _controller = TextEditingController();

  /// Choices made by tapping a name, by the typed name in lower case: a
  /// person's id, or null for a new person.
  final Map<String, int?> _picks = {};
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(
    PeopleProvider provider,
    QuickAddLine line,
    List<QuickAddEntry> entries,
  ) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await provider.quickAdd(line, entries);
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save. Your circle was not changed.'),
        ),
      );
      return;
    }
    navigator.pop();
    final count = entries.length;
    messenger.showSnackBar(
      SnackBar(
        content: Text('Saved $count ${count == 1 ? 'person' : 'people'}'),
      ),
    );
  }

  Future<void> _pick(QuickAddEntry entry) async {
    final tokens = context.tokens;
    const newPerson = -1;
    final choice = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text('Who is ${entry.typed}?'),
        children: [
          for (final person in entry.candidates)
            SimpleDialogOption(
              key: Key('quick-add-pick-${person.id}'),
              onPressed: () => Navigator.pop(dialogContext, person.id),
              child: Text(
                person.location.isEmpty
                    ? person.name
                    : '${person.name} · ${person.location}',
              ),
            ),
          SimpleDialogOption(
            key: const Key('quick-add-pick-new'),
            onPressed: () => Navigator.pop(dialogContext, newPerson),
            child: Text(
              'New person: ${entry.newName}',
              style: TextStyle(color: tokens.accentDeep),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _picks[entry.pickKey] = choice == newPerson ? null : choice;
    });
  }

  void _openFullForm() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute(builder: (_) => const FormScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final provider = Provider.of<PeopleProvider>(context);
    final line = QuickAddLine.parse(_controller.text);
    final entries = matchQuickAdd(line, provider.people, picks: _picks);
    final noteLine = line.noteLine(provider.today);
    final hasWork =
        entries.isNotEmpty &&
        (noteLine.isNotEmpty ||
            entries.any((entry) => entry.isNew || entry.addsCity));
    final canSave =
        hasWork &&
        !_saving &&
        provider.isInitialized &&
        !provider.isLocked &&
        entries.every((entry) => !entry.isUnsure);
    final count = entries.length;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.faint2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Quick add',
              style: GoogleFonts.nunito(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: tokens.text,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('quick-add-field'),
              controller: _controller,
              autofocus: true,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (canSave) _save(provider, line, entries);
              },
              style: GoogleFonts.nunito(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.text,
              ),
              decoration: InputDecoration(
                hintText: 'Mario from Santa Ana @ Costco - about NACT',
                hintStyle: GoogleFonts.nunito(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: tokens.faint,
                ),
                filled: true,
                fillColor: tokens.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: tokens.inputBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: tokens.inputBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: tokens.accentDeep, width: 2),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Names with commas · from city · @ where you met · - note',
              style: GoogleFonts.nunito(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            for (final entry in entries) _EntryRow(entry: entry, onTap: _pick),
            if (noteLine.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Each gets: $noteLine',
                key: const Key('quick-add-note-line'),
                style: GoogleFonts.nunito(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.text2,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _privacyNotice(tokens),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('quick-add-save'),
              onPressed: canSave ? () => _save(provider, line, entries) : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: tokens.accentDeep,
                foregroundColor: Theme.of(context).brightness == Brightness.dark
                    ? tokens.bg
                    : Colors.white,
                shape: const StadiumBorder(),
                textStyle: GoogleFonts.nunito(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              child: Text(
                count == 0
                    ? 'Save'
                    : 'Save $count ${count == 1 ? 'person' : 'people'}',
              ),
            ),
            TextButton(
              key: const Key('quick-add-full-form'),
              onPressed: _openFullForm,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: tokens.accentDeep,
              ),
              child: const Text('Open the full form instead'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _privacyNotice(DesignTokens tokens) {
    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('quick-add-privacy-notice'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const PrivacyScreen())),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Circle stores what you enter here on this device. '
                  'Notice at Collection',
                  style: GoogleFonts.nunito(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 20, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onTap});

  final QuickAddEntry entry;
  final ValueChanged<QuickAddEntry> onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final Person? person = entry.person;
    final String title;
    final String subtitle;
    final String tag;
    final Color tagBg;
    final Color tagText;
    if (person != null) {
      title = person.name;
      if (entry.keepsOtherCity) {
        subtitle =
            'Keeps ${person.location}, not ${entry.city} · '
            'change it in their profile';
      } else if (entry.addsCity) {
        subtitle = 'In your circle · adds ${entry.city}';
      } else {
        subtitle = person.location.isEmpty
            ? 'In your circle'
            : 'In your circle · ${person.location}';
      }
      tag = 'Match';
      tagBg = tokens.tagMintBg;
      tagText = tokens.tagMintText;
    } else if (entry.isNew) {
      title = entry.newName;
      final status = entry.candidates.isEmpty
          ? 'Not in your circle yet'
          : 'New person · tap to pick someone instead';
      subtitle = entry.city.isEmpty ? status : '${entry.city} · $status';
      tag = 'New';
      tagBg = tokens.tagWarmBg;
      tagText = tokens.tagWarmText;
    } else {
      title = entry.typed;
      subtitle = '${entry.candidates.length} people match · tap to pick';
      tag = 'Pick';
      tagBg = tokens.accentBg;
      tagText = tokens.accentDeep;
    }

    return InkWell(
      key: Key('quick-add-row-${entry.typed.toLowerCase()}'),
      onTap: entry.candidates.isEmpty ? null : () => onTap(entry),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.nunito(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: tokens.text,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.nunito(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tagBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tag,
                style: GoogleFonts.nunito(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: tagText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

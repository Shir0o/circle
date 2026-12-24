import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../models/life_stage.dart';
import '../models/person.dart';
import '../providers/people_provider.dart';
import '../theme/design_tokens.dart';
import 'profile_screen.dart';

class DirectoryScreen extends StatefulWidget {
  const DirectoryScreen({super.key});

  @override
  State<DirectoryScreen> createState() => _DirectoryScreenState();
}

class _DirectoryScreenState extends State<DirectoryScreen> {
  static const _filterDefs = [
    ('all', 'All'),
    ('child', 'Kids'),
    ('teen', 'Teens'),
    ('college', 'College'),
    ('working', 'Adult'),
  ];

  final TextEditingController _searchController = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Keep the field in step with the provider, including external resets.
    final query = Provider.of<PeopleProvider>(context).searchQuery;
    if (_searchController.text != query) {
      _searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch(PeopleProvider provider) {
    _searchController.clear();
    provider.setSearchQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<PeopleProvider>(context);
    final tokens = context.tokens;
    final brightness = Theme.of(context).brightness;
    final people = provider.filteredPeople;
    final total = provider.people.length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: title and count line beside the sort toggle. Add lives
            // in the tab bar. Enlarged text would squeeze the title into
            // wrapping, so the toggle drops below it instead.
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
              child: Builder(
                builder: (context) {
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Circle',
                        style: GoogleFonts.nunito(
                          fontSize: 27,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.54,
                          color: tokens.text,
                          height: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${people.length} of $total people',
                        style: GoogleFonts.nunito(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  );
                  final toggle = _SortToggle(
                    sort: provider.sort,
                    onChanged: provider.setSort,
                  );
                  if (MediaQuery.textScalerOf(context).scale(13) > 16) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        const SizedBox(height: 10),
                        toggle,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 12),
                      toggle,
                    ],
                  );
                },
              ),
            ),

            // Search field with a leading glyph and an in-field clear action.
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 10),
              child: TextField(
                key: const Key('directory-search-field'),
                controller: _searchController,
                onChanged: (val) => provider.setSearchQuery(val),
                decoration: InputDecoration(
                  hintText: 'Search people',
                  filled: true,
                  fillColor: tokens.surface,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  hintStyle: GoogleFonts.nunito(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.faint,
                  ),
                  prefixIcon: ExcludeSemantics(
                    child: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: tokens.muted,
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 48,
                  ),
                  suffixIcon: provider.searchQuery.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('directory-clear-search'),
                          tooltip: 'Clear search',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: tokens.muted,
                          ),
                          onPressed: () => _clearSearch(provider),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: tokens.inputBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: tokens.inputBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: tokens.accentDeep),
                  ),
                ),
              ),
            ),

            // Filter chips.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
              child: Row(
                children: _filterDefs.map((def) {
                  final (key, label) = def;
                  final stage = key == 'all'
                      ? null
                      : LifeStage.fromStorage(key);
                  final fillColor = key == 'all'
                      ? (brightness == Brightness.light
                            ? tokens.accentDeep
                            : tokens.accent)
                      : stage!.chipFill(brightness);
                  final activeTextColor = key == 'all'
                      ? (brightness == Brightness.light
                            ? Colors.white
                            : tokens.bg)
                      : stage!.chipText(brightness);
                  return _StageChip(
                    chipKey: key,
                    label: label,
                    count: provider.stageCounts[key] ?? 0,
                    isActive: provider.stageFilter == key,
                    dotColor: key == 'all' ? tokens.accent : stage!.avatarBg,
                    fillColor: fillColor,
                    activeTextColor: activeTextColor,
                    onTap: () => provider.setStageFilter(key),
                  );
                }).toList(),
              ),
            ),

            // People cards or an empty state.
            Expanded(child: _buildList(context, provider, people, tokens)),
          ],
        ),
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    PeopleProvider provider,
    List<Person> people,
    DesignTokens tokens,
  ) {
    final theme = Theme.of(context);

    // Render nothing until stored people have loaded, so returning users
    // never see the first-run empty state flash.
    if (!provider.isInitialized) return const SizedBox.shrink();

    if (provider.people.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline_rounded, size: 48, color: tokens.faint),
            const SizedBox(height: 12),
            Text(
              'Your circle is empty',
              style: GoogleFonts.nunito(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: tokens.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add your first person to get started',
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }

    if (people.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          // The shell extends the body under the translucent tab bar, so the
          // recovery action needs room to scroll clear of it.
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            80 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off_rounded, size: 36, color: tokens.faint),
              const SizedBox(height: 10),
              Text(
                'No one matches that yet.',
                textAlign: TextAlign.center,
                style: GoogleFonts.nunito(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                key: const Key('directory-clear-filters'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.accentDeep,
                  minimumSize: const Size(48, 48),
                  side: BorderSide(color: tokens.chipBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
                onPressed: () {
                  _clearSearch(provider);
                  provider.setStageFilter('all');
                },
                child: Text(
                  'Clear filters',
                  style: GoogleFonts.nunito(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        18,
        2,
        18,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: people.length,
      itemBuilder: (context, index) {
        final person = people[index];
        return _PersonCard(person: person, provider: provider);
      },
    );
  }
}

/// A two-way pill switching the list between A–Z and newest-added first.
class _SortToggle extends StatelessWidget {
  final PeopleSort sort;
  final ValueChanged<PeopleSort> onChanged;

  const _SortToggle({required this.sort, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      key: const Key('directory-sort'),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.chipBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _segment(tokens, PeopleSort.name, 'A–Z', 'Sort by name'),
          _segment(
            tokens,
            PeopleSort.recent,
            'Recent',
            'Sort by recently added',
          ),
        ],
      ),
    );
  }

  Widget _segment(
    DesignTokens tokens,
    PeopleSort value,
    String label,
    String semanticLabel,
  ) {
    final active = sort == value;
    return Semantics(
      button: true,
      selected: active,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: () => onChanged(value),
      child: GestureDetector(
        key: Key('sort-${value.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: active ? tokens.accentBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: GoogleFonts.nunito(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: active ? tokens.accentDeep : tokens.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _StageChip extends StatelessWidget {
  final String chipKey;
  final String label;
  final int count;
  final bool isActive;
  final Color dotColor;
  final Color fillColor;
  final Color activeTextColor;
  final VoidCallback onTap;

  const _StageChip({
    required this.chipKey,
    required this.label,
    required this.count,
    required this.isActive,
    required this.dotColor,
    required this.fillColor,
    required this.activeTextColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final labelColor = isActive ? activeTextColor : tokens.chipText;
    final countColor = isActive ? activeTextColor : tokens.muted;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: isActive,
        label: '$label, $count',
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          key: Key('chip-$chipKey'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isActive ? fillColor : tokens.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isActive ? fillColor : tokens.chipBorder,
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isActive) ...[
                      Container(
                        key: Key('chip-dot-$chipKey'),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: GoogleFonts.nunito(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: labelColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$count',
                      key: Key('chip-count-$chipKey'),
                      style: GoogleFonts.nunito(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: countColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final Person person;
  final PeopleProvider provider;

  const _PersonCard({required this.person, required this.provider});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final brightness = Theme.of(context).brightness;
    final meta = person.stage;
    final sub = person.subLine(referenceDate: provider.today);
    final metaLine = [
      if (person.location.isNotEmpty) person.location,
      ?person.birthdayLabel,
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: InkWell(
        onTap: () {
          provider.selectPerson(person);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ProfileScreen(person: person)),
          );
        },
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: meta.avatarBg,
                child: Text(
                  person.initials,
                  style: GoogleFonts.nunito(
                    color: meta.avatarColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 7,
                      runSpacing: 4,
                      children: [
                        Text(
                          person.name,
                          style: GoogleFonts.nunito(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.text,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: meta.pillBg(brightness),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: meta.avatarBg,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                meta.label,
                                style: GoogleFonts.nunito(
                                  color: meta.pillText(brightness),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        style: GoogleFonts.nunito(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaLine,
                        style: GoogleFonts.nunito(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.faint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '›',
                style: GoogleFonts.nunito(fontSize: 20, color: tokens.chevron),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

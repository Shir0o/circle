import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../models/overview_stats.dart';
import '../providers/people_provider.dart';
import '../theme/design_tokens.dart';
import 'settings_screen.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<PeopleProvider>(context);
    final tokens = context.tokens;
    final stats = provider.overviewStats;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(tokens, context),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  // Side by side, each tile only gets half the content width.
                  // On a compact screen or with enlarged text that starves the
                  // labels into mid-word wrapping, so stack them full width.
                  final stackTiles =
                      constraints.maxWidth < 300 ||
                      MediaQuery.textScalerOf(context).scale(12.5) > 16;

                  final totalTile = _statTile(
                    key: const Key('overview-total-tile'),
                    valueKey: const Key('overview-total'),
                    value: '${stats.total}',
                    valueColor: tokens.text,
                    label: 'people total',
                    labelColor: tokens.muted,
                    bg: tokens.surface,
                    border: tokens.border,
                  );
                  final birthdayTile = _statTile(
                    key: const Key('overview-birthday-tile'),
                    valueKey: const Key('overview-birthdays'),
                    value: '${stats.birthdaysThisMonth}',
                    valueColor: tokens.accentDeep,
                    label: 'birthdays this month',
                    labelColor: tokens.accentDeep,
                    bg: tokens.accentBg,
                    border: tokens.accentBorder,
                  );

                  if (stackTiles) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        totalTile,
                        const SizedBox(height: 12),
                        birthdayTile,
                      ],
                    );
                  }

                  // IntrinsicHeight keeps both tiles the same height when one
                  // label wraps to more lines than the other.
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: totalTile),
                        const SizedBox(width: 12),
                        Expanded(child: birthdayTile),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),
              _lifeStageCard(tokens, stats.stageStats),
              const SizedBox(height: 18),
              _topLocationsCard(tokens, stats.topLocations),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(DesignTokens tokens, BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your circle',
                style: GoogleFonts.nunito(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.48,
                  color: tokens.text,
                  height: 1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'A quick look at everyone',
                style: GoogleFonts.nunito(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const Key('circle-settings'),
          tooltip: 'Backup and MCP settings',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          ),
          icon: Icon(Icons.tune_rounded, color: tokens.muted),
        ),
      ],
    );
  }

  Widget _statTile({
    required Key key,
    required Key valueKey,
    required String value,
    required Color valueColor,
    required String label,
    required Color labelColor,
    required Color bg,
    required Color border,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            key: valueKey,
            style: GoogleFonts.nunito(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              color: valueColor,
              height: 1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.nunito(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: labelColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _lifeStageCard(DesignTokens tokens, List<StageStat> stageStats) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _microLabel(tokens, 'By life stage'),
          const SizedBox(height: 14),
          for (final stat in stageStats)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _stageRow(tokens, stat),
            ),
        ],
      ),
    );
  }

  Widget _stageRow(DesignTokens tokens, StageStat stat) {
    final stage = stat.stage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: stage.avatarBg,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              stage.label,
              style: GoogleFonts.nunito(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: tokens.text,
              ),
            ),
            const Spacer(),
            Text(
              '${stat.count}',
              key: Key('overview-stage-count-${stage.serialized}'),
              style: GoogleFonts.nunito(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: tokens.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: 9,
            color: tokens.track,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              key: Key('overview-stage-bar-${stage.serialized}'),
              widthFactor: stat.fraction,
              child: Container(color: stage.avatarBg),
            ),
          ),
        ),
      ],
    );
  }

  Widget _topLocationsCard(DesignTokens tokens, List<LocationStat> locations) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _microLabel(tokens, 'Top locations'),
          if (locations.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final loc in locations)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        loc.name,
                        style: GoogleFonts.nunito(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.text,
                        ),
                      ),
                    ),
                    Text(
                      '${loc.count}',
                      style: GoogleFonts.nunito(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _microLabel(DesignTokens tokens, String label) {
    return Text(
      label.toUpperCase(),
      style: GoogleFonts.nunito(
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.625,
        color: tokens.faint,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/design_tokens.dart';
import 'directory_screen.dart';
import 'birthdays_screen.dart';
import 'overview_screen.dart';
import 'form_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;

  void _switchTab(int index) {
    setState(() => _currentIndex = index);
  }

  void _handleTab(int index) {
    if (index == 3) {
      _openAdd();
    } else {
      _switchTab(index);
    }
  }

  void _openAdd() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FormScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Let tab content scroll beneath the translucent, blurred tab bar.
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    DirectoryScreen(
                      onSwitchTab: _switchTab,
                      onOpenAdd: _openAdd,
                    ),
                    const BirthdaysScreen(),
                    const OverviewScreen(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _CircleTabBar(
        currentIndex: _currentIndex,
        onSelect: _handleTab,
      ),
    );
  }
}

class _CircleTabBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelect;

  const _CircleTabBar({required this.currentIndex, required this.onSelect});

  static const _tabs = [
    (label: 'Directory', icon: Icons.people_outline_rounded),
    (label: 'Birthdays', icon: Icons.cake_outlined),
    (label: 'Overview', icon: Icons.bar_chart_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dark = Theme.of(context).brightness == Brightness.dark;

    // A floating pill of tabs beside a round Add button, lifted off the
    // bottom edge so tab content shows around it.
    return Padding(
      key: const Key('circle-tab-bar'),
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 12),
      child: Row(
        children: [
          Expanded(
            child: Container(
              key: const Key('tab-pill'),
              height: 64,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: tokens.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.45 : 0.12),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: [
                  for (final (index, tab) in _tabs.indexed) ...[
                    if (index > 0) const SizedBox(width: 4),
                    _tab(tokens, index, tab.label, tab.icon),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            button: true,
            label: 'Add',
            excludeSemantics: true,
            onTap: () => onSelect(3),
            child: GestureDetector(
              key: const Key('tab-add'),
              onTap: () => onSelect(3),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: tokens.accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: dark
                          ? Colors.black.withValues(alpha: 0.4)
                          : tokens.accentDeep.withValues(alpha: 0.32),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  size: 30,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The active tab widens to show its label; the others show their icon.
  Widget _tab(DesignTokens tokens, int index, String label, IconData icon) {
    final active = index == currentIndex;
    final color = active ? tokens.accentDeep : tokens.tabInactive;
    final id = label.toLowerCase();

    final tab = Semantics(
      button: true,
      selected: active,
      label: label,
      // The label above names the tab, so the visual label is hidden from
      // assistive tech to avoid a duplicate reading.
      excludeSemantics: true,
      onTap: () => onSelect(index),
      child: GestureDetector(
        key: Key('tab-$id'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(index),
        child: AnimatedContainer(
          key: Key('tab-bg-$id'),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          height: 48,
          padding: EdgeInsets.symmetric(horizontal: active ? 14 : 0),
          decoration: BoxDecoration(
            color: active ? tokens.accentBg : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: color),
              if (active) ...[
                const SizedBox(width: 8),
                // Shrink rather than overflow at large text scales.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: GoogleFonts.nunito(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return active ? Expanded(child: tab) : SizedBox(width: 48, child: tab);
  }
}

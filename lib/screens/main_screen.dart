import 'dart:ui';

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

  static const _tabs = ['Directory', 'Birthdays', 'Overview', 'Add'];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ClipRect(
      key: const Key('circle-tab-bar'),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          height: 64 + bottomInset,
          padding: EdgeInsets.only(bottom: bottomInset),
          decoration: BoxDecoration(
            color: tokens.tabbar,
            border: Border(top: BorderSide(color: tokens.border, width: 1)),
          ),
          child: Row(
            children: _tabs.asMap().entries.map((entry) {
              final index = entry.key;
              final label = entry.value;
              final isAdd = index == 3;
              final active = !isAdd && index == currentIndex;
              final color = active ? tokens.accentDeep : tokens.tabInactive;

              return Expanded(
                child: Semantics(
                  button: true,
                  selected: active,
                  label: label,
                  // The label above names the tab, so the visual label is
                  // hidden from assistive tech to avoid a duplicate reading.
                  excludeSemantics: true,
                  onTap: () => onSelect(index),
                  child: GestureDetector(
                    key: Key('tab-${label.toLowerCase()}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(index),
                    // Keep a gap between adjacent labels when enlarged text
                    // scales them down against a narrow cell.
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            key: Key('tab-dot-${label.toLowerCase()}'),
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: active
                                  ? tokens.accent
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(height: 5),
                          // Keep the label on one line at large text scales and
                          // shrink it rather than overflowing the fixed bar.
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                style: GoogleFonts.nunito(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: color,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

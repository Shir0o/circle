import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/clock.dart';
import 'providers/people_provider.dart';
import 'theme/app_theme.dart';
import 'screens/main_screen.dart';
import 'screens/storage_recovery_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const CircleApp());
}

class CircleApp extends StatelessWidget {
  final Clock? clock;
  final SharedPreferences? prefs;

  const CircleApp({super.key, this.clock, this.prefs});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<PeopleProvider>(
      create: (_) => PeopleProvider(clock: clock, prefs: prefs),
      child: MaterialApp(
        title: 'Circle',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.system,
        // A circle that cannot be opened gets a recovery screen, never an
        // empty app whose next save would replace it.
        home: Selector<PeopleProvider, bool>(
          selector: (_, provider) => provider.isLocked,
          builder: (_, locked, _) =>
              locked ? const StorageRecoveryScreen() : const _RecoveryNotice(),
        ),
      ),
    );
  }
}

/// The main app, plus a one-time note when an earlier copy of the circle can
/// be opened, pointing to where it can be restored or merged.
class _RecoveryNotice extends StatefulWidget {
  const _RecoveryNotice();

  @override
  State<_RecoveryNotice> createState() => _RecoveryNoticeState();
}

class _RecoveryNoticeState extends State<_RecoveryNotice> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final copies = context.select<PeopleProvider, int>(
      (p) => p.recoverableCopies.length,
    );
    if (copies > 0 && !_shown) {
      _shown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Circle found an earlier copy of your circle it can open. '
              'Restore or merge it in Settings → Recovered data.',
            ),
          ),
        );
      });
    }
    return const MainScreen();
  }
}

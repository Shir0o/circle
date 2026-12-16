import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/clock.dart';
import 'providers/people_provider.dart';
import 'theme/app_theme.dart';
import 'screens/main_screen.dart';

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
        home: const MainScreen(),
      ),
    );
  }
}

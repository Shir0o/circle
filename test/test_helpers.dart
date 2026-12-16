import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Completes any in-flight bundled Nunito loads and drains the system-font
/// relayout frame they schedule, so a test never ends with a pending callback.
Future<void> settleFonts(WidgetTester tester) async {
  await tester.runAsync(GoogleFonts.pendingFonts);
  await tester.pumpAndSettle();
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/person.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/services/circle_crypto.dart';

/// Completes any in-flight bundled Nunito loads and drains the system-font
/// relayout frame they schedule, so a test never ends with a pending callback.
Future<void> settleFonts(WidgetTester tester) async {
  await tester.runAsync(GoogleFonts.pendingFonts);
  await tester.pumpAndSettle();
}

/// The circle as stored on this device, read back the way the next launch
/// would: from preferences, decrypted with a key store that has nothing
/// cached. Fails if the stored circle is not encrypted.
Future<List<Person>> storedPeople(WidgetTester tester) async {
  final people = await tester.runAsync(() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('circle_people_v1');
    expect(stored, isNotNull, reason: 'nothing was saved');
    expect(CircleCrypto.isEncrypted(stored!), isTrue);
    final provider = PeopleProvider(
      prefs: prefs,
      keyStore: SecureCircleKeyStore(),
    );
    await provider.init();
    expect(provider.isLocked, isFalse);
    return provider.people;
  });
  return people!;
}

const _secureStoreChannel = MethodChannel(
  'plugins.it_nomads.com/flutter_secure_storage',
);

/// Answers the secure-store plugin's channel at once with an error, as a
/// device without a secure store would. This is the default for every test
/// (see flutter_test_config.dart).
void useNoSecureStore() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        _secureStoreChannel,
        (call) async => throw PlatformException(
          code: 'unavailable',
          message: 'No secure store in tests',
        ),
      );
}

/// A secure store that holds nothing and can be cleared, for the rest of the
/// current test.
void useEmptySecureStore() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        _secureStoreChannel,
        (call) async => switch (call.method) {
          'readAll' => <String, String>{},
          'delete' || 'deleteAll' => null,
          _ => throw PlatformException(code: 'unavailable'),
        },
      );
  addTearDown(useNoSecureStore);
}

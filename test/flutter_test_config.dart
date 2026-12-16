import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file. Tests have no secure-store plugin; answer its
/// channel at once with an error, as a device without a secure store would,
/// so the app's key-store calls complete inside widget tests' fake time.
/// Tests that need a working store inject `FakeSecureStorage`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => throw PlatformException(
          code: 'unavailable',
          message: 'No secure store in tests',
        ),
      );
  await testMain();
}

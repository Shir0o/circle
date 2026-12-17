import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:circle/services/circle_crypto.dart';

import 'test_helpers.dart';

/// Runs before every test file. Tests have no secure-store plugin; answer its
/// channel at once with an error, as a device without a secure store would,
/// so the app's key-store calls complete inside widget tests' fake time.
/// Tests that need a working store inject `FakeSecureStorage`.
///
/// The app-wide key store caches keys it has verified; each test starts as a
/// fresh launch would, without keys cached by an earlier test.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  useNoSecureStore();
  tearDown(SecureCircleKeyStore.instance.resetForTesting);
  await testMain();
}

import 'package:flutter_test/flutter_test.dart';

import 'package:circle/screens/local_data_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keysRemain message says the cloud copy was erased when it was', () {
    const result = DeleteAllResult(
      DeleteAllOutcome.keysRemain,
      cloudErased: true,
    );

    final message = deleteAllMessage(result);

    expect(message, contains('key store could not be read'));
    expect(
      message,
      contains('Your published cloud copy was deleted and AI app access'),
    );
  });

  test('keysRemain message stays local-only when no cloud copy was erased', () {
    const result = DeleteAllResult(DeleteAllOutcome.keysRemain);

    expect(deleteAllMessage(result), isNot(contains('published cloud copy')));
  });

  test('cloud failure message says nothing local was deleted and why', () {
    const result = DeleteAllResult(
      DeleteAllOutcome.cloudFailed,
      cloudProblem: 'OAuth provider unavailable',
    );

    final message = deleteAllMessage(result);

    expect(message, startsWith('No local data was deleted.'));
    expect(message, contains('OAuth provider unavailable.'));
    expect(message, contains('clear the Sync token under AI apps (MCP)'));
  });
}

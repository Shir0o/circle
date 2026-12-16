import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/services/circle_backup.dart';

void main() {
  const passphrase = 'correct horse battery staple';

  final maya = Person(
    id: 1,
    name: 'Maya Chen',
    stage: LifeStage.college,
    bMonth: 7,
    bDay: 4,
    bYear: 2004,
    major: 'Biology',
    interests: const ['Reading'],
  );

  test('an encrypted backup round-trips every person field', () async {
    final encoded = await CircleBackup.encode(
      [maya],
      passphrase: passphrase,
      exportedAt: DateTime.utc(2026, 12, 11),
    );
    final restored = await CircleBackup.decode(encoded, passphrase: passphrase);

    expect(CircleBackup.isEncrypted(encoded), isTrue);
    expect(encoded, contains('"version": 2'));
    expect(encoded, isNot(contains('Maya Chen')));
    expect(encoded, isNot(contains('Biology')));
    expect(restored, hasLength(1));
    expect(restored.single.name, 'Maya Chen');
    expect(restored.single.major, 'Biology');
    expect(restored.single.interests, ['Reading']);
  });

  test('an encrypted backup needs the right passphrase', () async {
    final encoded = await CircleBackup.encode([maya], passphrase: passphrase);

    await expectLater(CircleBackup.decode(encoded), throwsFormatException);
    await expectLater(
      CircleBackup.decode(encoded, passphrase: 'wrong passphrase'),
      throwsFormatException,
    );
  });

  test('a tampered encrypted backup is rejected', () async {
    final encoded = await CircleBackup.encode([maya], passphrase: passphrase);
    final map = jsonDecode(encoded) as Map<String, dynamic>;
    final envelope = map['encrypted'] as String;
    final parts = envelope.split(':');
    final cipher = parts[4];
    final tampered =
        '${parts.sublist(0, 4).join(':')}:${cipher.substring(0, cipher.length - 2)}AA:${parts[5]}';
    map['encrypted'] = tampered;

    await expectLater(
      CircleBackup.decode(jsonEncode(map), passphrase: passphrase),
      throwsFormatException,
    );
  });

  test('a bare people array from an older build is accepted', () async {
    final restored = await CircleBackup.decode(jsonEncode([maya.toJson()]));
    expect(restored.single.name, 'Maya Chen');
  });

  test('legacy plain object backups still restore', () async {
    final legacy = jsonEncode({
      'app': 'circle',
      'version': 1,
      'people': [maya.toJson()],
    });
    final restored = await CircleBackup.decode(legacy);
    expect(restored.single.name, 'Maya Chen');
  });

  test('duplicate ids, missing names, and non-JSON are rejected', () async {
    await expectLater(
      CircleBackup.decode('[{"id":1,"name":"A"},{"id":1,"name":"B"}]'),
      throwsFormatException,
    );
    await expectLater(
      CircleBackup.decode('[{"id":1,"name":"  "}]'),
      throwsFormatException,
    );
    await expectLater(CircleBackup.decode('not json'), throwsFormatException);
  });

  test('backup file names are date-stamped', () {
    expect(
      CircleBackupFiles.fileName(DateTime(2026, 12, 9)),
      'circle-backup-2026-12-09.json',
    );
  });
}

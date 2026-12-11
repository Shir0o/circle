import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/services/circle_backup.dart';

void main() {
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

  test('a backup round-trips every person field', () {
    final encoded = CircleBackup.encode([maya], exportedAt: DateTime.utc(2026, 12, 11));
    final restored = CircleBackup.decode(encoded);

    expect(restored, hasLength(1));
    expect(restored.single.name, 'Maya Chen');
    expect(restored.single.major, 'Biology');
    expect(restored.single.interests, ['Reading']);
    expect(encoded, contains('"version": 1'));
    expect(encoded, contains('2026-12-11T00:00:00.000Z'));
  });

  test('a bare people array from an older build is accepted', () {
    final restored = CircleBackup.decode(jsonEncode([maya.toJson()]));
    expect(restored.single.name, 'Maya Chen');
  });

  test('duplicate ids, missing names, and non-JSON are rejected', () {
    expect(
      () => CircleBackup.decode('[{"id":1,"name":"A"},{"id":1,"name":"B"}]'),
      throwsFormatException,
    );
    expect(
      () => CircleBackup.decode('[{"id":1,"name":"  "}]'),
      throwsFormatException,
    );
    expect(() => CircleBackup.decode('not json'), throwsFormatException);
  });

  test('backup file names are date-stamped', () {
    expect(CircleBackupFiles.fileName(DateTime(2026, 12, 9)), 'circle-backup-2026-12-09.json');
  });
}

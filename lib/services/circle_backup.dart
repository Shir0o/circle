import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/person.dart';

/// The on-disk Circle backup. It is deliberately plain JSON: a personal
/// directory should be easy to read, keep, and restore without Circle.
class CircleBackup {
  const CircleBackup._();

  static const int version = 1;

  static String encode(List<Person> people, {DateTime? exportedAt}) {
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'circle',
      'version': version,
      'exportedAt': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'people': [for (final person in people) person.toJson()],
    });
  }

  /// Reads either the current object shape or an older bare people array.
  /// Every person must have a unique integer id and a non-empty name; a
  /// malformed file fails before the provider is touched.
  static List<Person> decode(String source) {
    final dynamic parsed;
    try {
      parsed = jsonDecode(source);
    } on FormatException {
      throw const FormatException('That file is not valid JSON.');
    }
    final dynamic rawPeople = parsed is List ? parsed : parsed is Map ? parsed['people'] : null;
    if (rawPeople is! List) {
      throw const FormatException('That file does not contain a Circle people list.');
    }
    final ids = <int>{};
    final people = <Person>[];
    for (final entry in rawPeople) {
      if (entry is! Map) {
        throw const FormatException('Every person in the backup must be an object.');
      }
      final map = Map<String, dynamic>.from(entry);
      final id = map['id'];
      final name = (map['name'] as String?)?.trim() ?? '';
      if (id is! int || id <= 0) {
        throw const FormatException('Every person needs a positive integer id.');
      }
      if (name.isEmpty) {
        throw const FormatException('Every person needs a name.');
      }
      if (!ids.add(id)) {
        throw const FormatException('The backup contains the same person twice.');
      }
      people.add(Person.fromJson(map));
    }
    return people;
  }
}

/// File-picker side of backup and restore. Kept apart from [CircleBackup] so
/// encoding and validation stay pure and testable.
class CircleBackupFiles {
  const CircleBackupFiles._();

  static String fileName([DateTime? date]) {
    final day = date ?? DateTime.now();
    final month = day.month.toString().padLeft(2, '0');
    final dayOfMonth = day.day.toString().padLeft(2, '0');
    return 'circle-backup-${day.year}-$month-$dayOfMonth.json';
  }

  /// Opens the platform save dialog. Returns false when the person cancels.
  static Future<bool> save(List<Person> people, {DateTime? date}) async {
    final result = await FilePicker.saveFile(
      dialogTitle: 'Save Circle backup',
      fileName: fileName(date),
      mimeType: 'application/json',
      bytes: Uint8List.fromList(utf8.encode(CircleBackup.encode(people, exportedAt: date))),
    );
    return result != null;
  }

  /// Opens a JSON backup picker. Returns null when the person cancels.
  static Future<List<Person>?> pick() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Restore a Circle backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null) return null;
    try {
      return CircleBackup.decode(utf8.decode(await file.readAsBytes()));
    } on FormatException {
      rethrow;
    } on Exception {
      throw const FormatException('The file could not be read.');
    }
  }
}

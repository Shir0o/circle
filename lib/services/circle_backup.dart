import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../models/person.dart';
import 'circle_crypto.dart';

/// The on-disk Circle backup. Backups are encrypted with a passphrase the
/// person chooses, so the file can be kept or moved without exposing their
/// circle. Legacy plain JSON backups are still readable.
class CircleBackup {
  const CircleBackup._();

  static const int version = 2;

  static Future<String> encode(
    List<Person> people, {
    required String passphrase,
    DateTime? exportedAt,
  }) async {
    if (passphrase.trim().isEmpty) {
      throw const FormatException('A backup passphrase is required.');
    }
    final exported = (exportedAt ?? DateTime.now()).toUtc().toIso8601String();
    final payload = const JsonEncoder.withIndent('  ').convert({
      'app': 'circle',
      'version': version,
      'exportedAt': exported,
      'people': [for (final person in people) person.toJson()],
    });
    final encrypted = await CircleCrypto.encryptWithPassphrase(
      payload,
      passphrase,
    );
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'circle',
      'version': version,
      'exportedAt': exported,
      'encrypted': encrypted,
    });
  }

  /// Whether [source] is a passphrase-encrypted backup file.
  static bool isEncrypted(String source) {
    try {
      final parsed = jsonDecode(source);
      return parsed is Map && parsed['encrypted'] is String;
    } on FormatException {
      return false;
    }
  }

  /// Reads an encrypted backup (given its [passphrase]) or a legacy plain
  /// JSON object/array. Every person must have a unique positive integer id
  /// and a non-empty name; a malformed file fails before the provider is
  /// touched.
  static Future<List<Person>> decode(
    String source, {
    String? passphrase,
  }) async {
    final dynamic outer;
    try {
      outer = jsonDecode(source);
    } on FormatException {
      throw const FormatException('That file is not valid JSON.');
    }

    dynamic parsed = outer;
    if (outer is Map && outer['encrypted'] is String) {
      if (passphrase == null || passphrase.trim().isEmpty) {
        throw const FormatException(
          'That backup is encrypted. Enter its passphrase to restore it.',
        );
      }
      final clear = await CircleCrypto.decryptWithPassphrase(
        outer['encrypted'] as String,
        passphrase,
      );
      try {
        parsed = jsonDecode(clear);
      } on FormatException {
        throw const FormatException('That backup could not be read.');
      }
    }

    final dynamic rawPeople = parsed is List
        ? parsed
        : parsed is Map
        ? parsed['people']
        : null;
    if (rawPeople is! List) {
      throw const FormatException(
        'That file does not contain a Circle people list.',
      );
    }
    final ids = <int>{};
    final people = <Person>[];
    for (final entry in rawPeople) {
      if (entry is! Map) {
        throw const FormatException(
          'Every person in the backup must be an object.',
        );
      }
      final map = Map<String, dynamic>.from(entry);
      final id = map['id'];
      final name = (map['name'] as String?)?.trim() ?? '';
      if (id is! int || id <= 0) {
        throw const FormatException(
          'Every person needs a positive integer id.',
        );
      }
      if (name.isEmpty) {
        throw const FormatException('Every person needs a name.');
      }
      if (!ids.add(id)) {
        throw const FormatException(
          'The backup contains the same person twice.',
        );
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
  static Future<bool> save(
    List<Person> people, {
    required String passphrase,
    DateTime? date,
  }) async {
    final encoded = await CircleBackup.encode(
      people,
      passphrase: passphrase,
      exportedAt: date,
    );
    final result = await FilePicker.saveFile(
      dialogTitle: 'Save Circle backup',
      fileName: fileName(date),
      mimeType: 'application/json',
      bytes: Uint8List.fromList(utf8.encode(encoded)),
    );
    return result != null;
  }

  /// Opens a backup picker and returns the raw file text. Returns null when
  /// the person cancels.
  static Future<String?> pickSource() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Restore a Circle backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null) return null;
    try {
      return utf8.decode(await file.readAsBytes());
    } on Exception {
      throw const FormatException('The file could not be read.');
    }
  }
}

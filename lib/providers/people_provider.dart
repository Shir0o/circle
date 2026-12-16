import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/clock.dart';
import '../models/life_stage.dart';
import '../models/overview_stats.dart';
import '../models/person.dart';
import '../services/circle_crypto.dart';
import '../services/circle_mcp.dart';

/// How the Directory orders people: alphabetically, or newest-added first.
enum PeopleSort { name, recent }

/// Why a stored, encrypted circle could not be opened.
enum CircleStorageProblem { keyMissing, keyUnreadable, cannotDecrypt }

class PeopleProvider extends ChangeNotifier {
  static const String _storageKey = 'circle_people_v1';
  static const String _backupKey = 'circle_people_v1_backup';
  static const String _stagingKey = 'circle_people_v1_encrypting';
  static const String _lockedPrefix = 'circle_people_v1_locked_';

  final Clock _clock;
  final SharedPreferences? _prefs;
  final CircleKeyStore _keyStore;

  List<Person> _people = [];
  String _searchQuery = '';
  String _stageFilter = 'all';
  PeopleSort _sort = PeopleSort.name;
  Person? _selectedPerson;
  bool _isInitialized = false;
  CircleStorageProblem? _problem;
  Future<void>? _loading;

  List<Person> get people => _people;
  String get searchQuery => _searchQuery;
  String get stageFilter => _stageFilter;
  PeopleSort get sort => _sort;
  Person? get selectedPerson => _selectedPerson;
  bool get isInitialized => _isInitialized;

  /// Why the stored circle could not be opened, or null when it is usable.
  CircleStorageProblem? get storageProblem => _problem;
  bool get isLocked => _problem != null;
  DateTime get today => _clock.today;

  PeopleProvider({
    Clock? clock,
    SharedPreferences? prefs,
    CircleKeyStore? keyStore,
  }) : _clock = clock ?? Clock(),
       // ignore: prefer_initializing_formals
       _prefs = prefs,
       _keyStore = keyStore ?? SecureCircleKeyStore.instance {
    init();
  }

  /// Loads the circle once; later calls share the same load.
  Future<void> init() => _loading ??= _load();

  /// Retry reading a locked circle, for example after the secure key store
  /// was briefly unavailable.
  Future<void> retryUnlock() {
    _loading = null;
    return init();
  }

  Future<void> _load() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _problem = null;

    final stored = prefs.getString(_storageKey);
    if (stored == null || stored.isEmpty) {
      // First run: stay empty, nothing is written until the first save.
      _people = [];
    } else if (CircleCrypto.isEncrypted(stored)) {
      // A crash after the migration swap can leave its staging copy behind.
      await prefs.remove(_stagingKey);
      await _unlock(stored);
    } else {
      try {
        _people = _decodePeople(stored);
        await _encryptPlaintext(prefs, stored);
      } on Object {
        // Preserve the raw payload under a backup key; start empty and never
        // overwrite the original key on read.
        await prefs.setString(_backupKey, stored);
        _people = [];
      }
    }

    _isInitialized = true;
    notifyListeners();
  }

  /// Decrypts the stored circle. If the key is missing or unreadable, or does
  /// not open the data, the circle is locked: nothing is loaded, nothing is
  /// copied over, and [_persist] refuses to write until the person retries or
  /// chooses to start fresh.
  Future<void> _unlock(String stored) async {
    final List<int> key;
    try {
      key = await _keyStore.existingKey();
    } on CircleKeyUnavailable catch (error) {
      _lock(
        error.problem == CircleKeyProblem.missing
            ? CircleStorageProblem.keyMissing
            : CircleStorageProblem.keyUnreadable,
        error,
      );
      return;
    }
    try {
      _people = _decodePeople(await CircleCrypto.decrypt(stored, key));
    } on Object catch (error) {
      _lock(CircleStorageProblem.cannotDecrypt, error);
    }
  }

  void _lock(CircleStorageProblem problem, Object error) {
    debugPrint('Circle: stored circle is locked (${problem.name}): $error');
    _problem = problem;
    _people = [];
    _selectedPerson = null;
  }

  static List<Person> _decodePeople(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! List) {
      throw const FormatException('stored data is not a list');
    }
    return decoded
        .map((e) => Person.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// One-time migration of a legacy plaintext circle: write an encrypted
  /// copy, check it decrypts to the same text, swap it in (which replaces the
  /// plaintext), then drop the copy. Any failure leaves the plaintext as it
  /// was, so the next launch tries again.
  Future<void> _encryptPlaintext(
    SharedPreferences prefs,
    String plaintext,
  ) async {
    try {
      final key = await _keyStore.keyForWriting();
      await prefs.setString(
        _stagingKey,
        await CircleCrypto.encrypt(plaintext, key),
      );
      final copy = prefs.getString(_stagingKey);
      if (copy == null || await CircleCrypto.decrypt(copy, key) != plaintext) {
        throw StateError('the encrypted copy did not match');
      }
      await prefs.setString(_storageKey, copy);
      await prefs.remove(_stagingKey);
    } on Object catch (error) {
      debugPrint(
        'Circle: could not encrypt the stored circle yet; keeping it as is '
        'and retrying next launch ($error)',
      );
    }
  }

  /// Leave a locked circle behind and continue with an empty one, or with
  /// [restore] (people read from a backup). The locked data is moved, never
  /// deleted: it is kept under a timestamped key in case its key comes back.
  Future<void> startFresh({List<Person>? restore}) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final stored = prefs.getString(_storageKey);
    if (stored != null && stored.isNotEmpty) {
      final aside = '$_lockedPrefix${DateTime.now().microsecondsSinceEpoch}';
      await prefs.setString(aside, stored);
      if (prefs.getString(aside) != stored) {
        throw StateError('could not set the locked circle aside');
      }
      await prefs.remove(_storageKey);
    }
    _problem = null;
    _people = List<Person>.from(restore ?? const <Person>[]);
    _selectedPerson = null;
    if (restore != null) await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    if (_problem != null) {
      // Never replace a circle that could not be read.
      throw StateError('Circle is locked; the stored circle was not changed.');
    }
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final jsonString = jsonEncode(_people.map((p) => p.toJson()).toList());
    final encrypted = await CircleCrypto.encrypt(
      jsonString,
      await _keyStore.keyForWriting(),
    );
    await prefs.setString(_storageKey, encrypted);
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setStageFilter(String filter) {
    _stageFilter = filter;
    notifyListeners();
  }

  void setSort(PeopleSort sort) {
    _sort = sort;
    notifyListeners();
  }

  void selectPerson(Person? person) {
    _selectedPerson = person;
    notifyListeners();
  }

  void selectPersonById(int id) {
    Person? found;
    for (final p in _people) {
      if (p.id == id) {
        found = p;
        break;
      }
    }
    _selectedPerson = found;
    notifyListeners();
  }

  Future<void> savePerson(Person person) async {
    final index = _people.indexWhere((p) => p.id == person.id);
    if (index >= 0) {
      _people[index] = person;
    } else {
      _people.add(person);
    }
    _selectedPerson = person;
    await _persist();
    notifyListeners();
  }

  Future<void> deletePerson(int id) async {
    _people.removeWhere((p) => p.id == id);
    if (_selectedPerson?.id == id) {
      _selectedPerson = null;
    }
    await _persist();
    notifyListeners();
  }

  /// Apply queued MCP changes. MCP never edits Circle directly; the app does,
  /// so a person can review the result. Invalid requests are skipped and stay
  /// queued rather than being silently dropped.
  Future<McpApplyResult> applyMcpChanges(List<CircleMcpChange> changes) async {
    final next = List<Person>.from(_people);
    final applied = <String>[];
    final skipped = <String>[];
    var nextId = next.fold<int>(0, (maxId, person) => max(maxId, person.id));

    for (final change in changes) {
      try {
        switch (change.op) {
          case 'add':
            final raw = Map<String, dynamic>.from(change.person ?? const {});
            final name = (raw['name'] as String?)?.trim() ?? '';
            if (name.isEmpty) {
              skipped.add(change.id);
              continue;
            }
            raw['id'] = ++nextId;
            raw['name'] = name;
            next.add(Person.fromJson(raw));
            applied.add(change.id);
          case 'update':
            final index = next.indexWhere(
              (person) => person.id == change.personId,
            );
            if (index < 0 || change.changes == null) {
              skipped.add(change.id);
              continue;
            }
            final merged = Map<String, dynamic>.from(next[index].toJson());
            merged.addAll(change.changes!);
            merged['id'] = next[index].id;
            final name = (merged['name'] as String?)?.trim() ?? '';
            if (name.isEmpty) {
              skipped.add(change.id);
              continue;
            }
            merged['name'] = name;
            next[index] = Person.fromJson(merged);
            applied.add(change.id);
          case 'delete':
            final before = next.length;
            next.removeWhere((person) => person.id == change.personId);
            if (next.length == before) {
              skipped.add(change.id);
            } else {
              applied.add(change.id);
            }
          default:
            skipped.add(change.id);
        }
      } on Object {
        skipped.add(change.id);
      }
    }

    if (applied.isNotEmpty) {
      _people = next;
      if (_selectedPerson != null) {
        final selectedId = _selectedPerson!.id;
        final updated = _people
            .where((person) => person.id == selectedId)
            .firstOrNull;
        _selectedPerson = updated;
      }
      await _persist();
      notifyListeners();
    }
    return McpApplyResult(appliedIds: applied, skippedIds: skipped);
  }

  /// Replace the whole circle from a backup. The backup is decoded and
  /// validated before this is called; the current key is overwritten only after
  /// the new list is ready.
  Future<void> replacePeople(List<Person> people) async {
    _people = List<Person>.from(people);
    if (_selectedPerson != null &&
        !_people.any((person) => person.id == _selectedPerson!.id)) {
      _selectedPerson = null;
    }
    await _persist();
    notifyListeners();
  }

  /// Remove every local person and the stored payloads (consumer deletion).
  Future<void> clearAll() async {
    _people = [];
    _selectedPerson = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(_backupKey);
    await prefs.remove(_stagingKey);
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(_lockedPrefix)) await prefs.remove(key);
    }
    _problem = null;
    notifyListeners();
  }

  List<Person> get filteredPeople {
    final q = _searchQuery.trim().toLowerCase();
    final filter = _stageFilter;
    final list = _people.where((p) {
      final matchesStage = (filter == 'all' || p.stage.serialized == filter);
      final matchesQuery = q.isEmpty || p.name.toLowerCase().contains(q);
      return matchesStage && matchesQuery;
    }).toList();

    if (_sort == PeopleSort.recent) {
      // Ids only grow: the form stamps the creation time and MCP adds take
      // the next id above the highest, so the largest id is the newest.
      list.sort((a, b) => b.id.compareTo(a.id));
    } else {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return list;
  }

  Map<String, int> get stageCounts {
    final counts = <String, int>{'all': _people.length};
    for (final stage in LifeStage.values) {
      counts[stage.serialized] = _people.where((p) => p.stage == stage).length;
    }
    return counts;
  }

  OverviewStats get overviewStats =>
      OverviewStats.fromPeople(_people, _clock.today);
}

class McpApplyResult {
  const McpApplyResult({required this.appliedIds, required this.skippedIds});

  final List<String> appliedIds;
  final List<String> skippedIds;

  int get applied => appliedIds.length;
  int get skipped => skippedIds.length;
}

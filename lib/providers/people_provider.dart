import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/clock.dart';
import '../models/life_stage.dart';
import '../models/overview_stats.dart';
import '../models/person.dart';
import '../services/circle_crypto.dart';
import '../services/circle_mcp.dart';

/// How the Directory orders people: alphabetically, or newest-added first.
enum PeopleSort { name, recent }

class PeopleProvider extends ChangeNotifier {
  static const String _storageKey = 'circle_people_v1';
  static const String _backupKey = 'circle_people_v1_backup';

  final Clock _clock;
  final SharedPreferences? _prefs;
  final CircleKeyStore _keyStore;

  List<Person> _people = [];
  String _searchQuery = '';
  String _stageFilter = 'all';
  PeopleSort _sort = PeopleSort.name;
  Person? _selectedPerson;
  bool _isInitialized = false;

  List<Person> get people => _people;
  String get searchQuery => _searchQuery;
  String get stageFilter => _stageFilter;
  PeopleSort get sort => _sort;
  Person? get selectedPerson => _selectedPerson;
  bool get isInitialized => _isInitialized;
  DateTime get today => _clock.today;

  PeopleProvider({
    Clock? clock,
    SharedPreferences? prefs,
    CircleKeyStore? keyStore,
  }) : _clock = clock ?? Clock(),
       // ignore: prefer_initializing_formals
       _prefs = prefs,
       _keyStore = keyStore ?? SecureCircleKeyStore() {
    init();
  }

  Future<void> init() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();

    final jsonString = prefs.getString(_storageKey);
    var migrated = false;
    if (jsonString != null && jsonString.isNotEmpty) {
      try {
        String decodedJson;
        final encrypted = CircleCrypto.isEncrypted(jsonString);
        if (encrypted) {
          decodedJson = await CircleCrypto.decrypt(
            jsonString,
            await _keyStore.deviceKey(),
          );
        } else {
          decodedJson = jsonString;
        }
        final decoded = jsonDecode(decodedJson);
        if (decoded is! List) {
          throw const FormatException('stored data is not a list');
        }
        _people = decoded
            .map((e) => Person.fromJson(e as Map<String, dynamic>))
            .toList();
        migrated = !encrypted;
      } catch (_) {
        // Preserve the raw payload under a backup key; start empty and never
        // overwrite the original key on read.
        await prefs.setString(_backupKey, jsonString);
        _people = [];
      }
    } else {
      // First run: stay empty, nothing is written until the first save.
      _people = [];
    }

    _isInitialized = true;
    notifyListeners();

    if (migrated) {
      // Legacy plaintext storage is upgraded to an encrypted envelope at the
      // next opportunity without ever leaving the original readable. The
      // people are already in memory, so the upgrade never delays first paint.
      try {
        await _persist();
      } on Object {
        // A failed upgrade keeps the in-memory data; the next save retries.
      }
    }
  }

  Future<void> _persist() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final jsonString = jsonEncode(_people.map((p) => p.toJson()).toList());
    final encrypted = await CircleCrypto.encrypt(
      jsonString,
      await _keyStore.deviceKey(),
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
    notifyListeners();
    await _persist();
  }

  Future<void> deletePerson(int id) async {
    _people.removeWhere((p) => p.id == id);
    if (_selectedPerson?.id == id) {
      _selectedPerson = null;
    }
    notifyListeners();
    await _persist();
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
      notifyListeners();
      await _persist();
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
    notifyListeners();
    await _persist();
  }

  /// Remove every local person and the stored payloads (consumer deletion).
  Future<void> clearAll() async {
    _people = [];
    _selectedPerson = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(_backupKey);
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

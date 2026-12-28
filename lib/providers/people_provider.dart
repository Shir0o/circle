import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/clock.dart';
import '../models/life_stage.dart';
import '../models/overview_stats.dart';
import '../models/person.dart';
import '../models/quick_add.dart';
import '../services/circle_crypto.dart';
import '../services/circle_mcp.dart';

/// How the Directory orders people: alphabetically, or newest-added first.
enum PeopleSort { name, recent }

/// Why a stored, encrypted circle could not be opened.
enum CircleStorageProblem { keyMissing, keyUnreadable, cannotDecrypt }

/// What merging a recovered copy adds: people whose id is new, plus people
/// whose id clashes with someone different (under a new id). People
/// identical to someone in the circle are counted, not added twice.
class MergePlan {
  const MergePlan._(
    this.add, {
    required this.identical,
    required this.renumbered,
  });

  final List<Person> add;
  final int identical;
  final int renumbered;
}

/// An earlier copy of a circle that can be opened and restored or merged.
class RecoverableCircle {
  const RecoverableCircle._(this.key, this.people);

  /// The preference it is stored under.
  final String key;
  final List<Person> people;
}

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
  Future<void> _writes = Future<void>.value();
  List<RecoverableCircle> _recoverable = [];
  int _unopenableCopies = 0;

  List<Person> get people => _people;
  String get searchQuery => _searchQuery;
  String get stageFilter => _stageFilter;
  PeopleSort get sort => _sort;
  Person? get selectedPerson => _selectedPerson;
  bool get isInitialized => _isInitialized;

  /// Why the stored circle could not be opened, or null when it is usable.
  CircleStorageProblem? get storageProblem => _problem;
  bool get isLocked => _problem != null;

  /// Earlier copies of a circle that a key on this device opens.
  List<RecoverableCircle> get recoverableCopies => _recoverable;

  /// Earlier copies that no key on this device opens.
  int get unopenableCopies => _unopenableCopies;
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

  /// Read a locked circle again, for example after the secure key store was
  /// briefly unavailable. The circle stays locked until this succeeds.
  Future<void> retryUnlock() async {
    await init();
    await (_loading = _load());
  }

  Future<void> _load() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();

    var people = <Person>[];
    CircleStorageProblem? problem;
    String? plaintext;
    final stored = prefs.getString(_storageKey);
    if (stored == null || stored.isEmpty) {
      // First run: stay empty, nothing is written until the first save.
    } else if (CircleCrypto.isEncrypted(stored)) {
      // A crash after the migration swap can leave its staging copy behind.
      if (prefs.containsKey(_stagingKey)) await prefs.remove(_stagingKey);
      (people, problem) = await _unlock(stored);
    } else {
      try {
        people = _decodePeople(stored);
        plaintext = stored;
      } on Object {
        // Damaged plaintext: keep the raw payload aside and start empty. The
        // original key is never overwritten on read.
        await _keepDamaged(prefs, stored);
      }
    }

    _problem = problem;
    _people = problem == null ? people : [];
    if (problem != null) _selectedPerson = null;
    await _scanCopies(prefs);
    _isInitialized = true;
    notifyListeners();

    // The people are already shown; encrypting legacy plaintext never delays
    // first paint. Writes wait for it, since they wait for [init].
    if (plaintext != null) await _encryptPlaintext(prefs, plaintext);
  }

  /// Opens the stored circle, or says why it is locked. A locked circle is
  /// not loaded, not copied and not overwritten: [_persist] refuses to write
  /// until it opens or the person chooses to start fresh.
  Future<(List<Person>, CircleStorageProblem?)> _unlock(String stored) async {
    final List<int> key;
    try {
      key = await _keyStore.keyFor(stored);
    } on CircleKeyUnavailable catch (error) {
      debugPrint('Circle: stored circle is locked: $error');
      return (
        <Person>[],
        error.problem == CircleKeyProblem.missing
            ? CircleStorageProblem.keyMissing
            : CircleStorageProblem.keyUnreadable,
      );
    }
    try {
      return (_decodePeople(await CircleCrypto.decrypt(stored, key)), null);
    } on Object catch (error) {
      debugPrint('Circle: stored circle could not be decrypted: $error');
      return (<Person>[], CircleStorageProblem.cannotDecrypt);
    }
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

  /// Keeps an unreadable plaintext payload encrypted under the backup key, or
  /// beside it when that already holds something, so no earlier copy is
  /// overwritten and damaged data is never stored as plaintext.
  Future<void> _keepDamaged(SharedPreferences prefs, String raw) async {
    final String encrypted;
    final List<int> key;
    try {
      key = await _keyStore.keyForWriting();
      encrypted = await CircleCrypto.encrypt(raw, key);
    } on Object catch (error) {
      // The original payload stays under [_storageKey]: reads never overwrite
      // it. Do not persist the damaged data unencrypted.
      debugPrint('Circle: damaged circle backup was not encrypted: $error');
      rethrow;
    }
    final existing = prefs.getString(_backupKey);
    var alreadyKept = false;
    if (existing != null) {
      try {
        alreadyKept = await CircleCrypto.decrypt(existing, key) == raw;
      } on Object {
        alreadyKept = false;
      }
    }
    if (!alreadyKept) {
      final backupKey = existing == null
          ? _backupKey
          : '${_backupKey}_${DateTime.now().microsecondsSinceEpoch}';
      if (!await prefs.setString(backupKey, encrypted) ||
          prefs.getString(backupKey) != encrypted) {
        throw StateError('the damaged circle backup was not written');
      }
    }
    await prefs.remove(_storageKey);
  }

  /// One-time migration of a legacy plaintext circle: write an encrypted
  /// copy, decrypt that copy with the key read back from storage and compare,
  /// swap it in (which replaces the plaintext), then drop the copy. Any
  /// failure leaves the plaintext as it was, so the next launch tries again.
  Future<void> _encryptPlaintext(
    SharedPreferences prefs,
    String plaintext,
  ) async {
    try {
      final key = await _keyStore.keyForWriting();
      final staged = await CircleCrypto.encrypt(plaintext, key);
      if (!await prefs.setString(_stagingKey, staged)) {
        throw StateError('the encrypted copy was not written');
      }
      final copy = prefs.getString(_stagingKey);
      if (copy == null) throw StateError('the encrypted copy is missing');
      final stored = await _keyStore.keyFor(copy, fresh: true);
      if (await CircleCrypto.decrypt(copy, stored) != plaintext) {
        throw StateError('the encrypted copy did not match');
      }
      if (!await prefs.setString(_storageKey, copy)) {
        throw StateError('the encrypted copy was not swapped in');
      }
      await prefs.remove(_stagingKey);
    } on Object catch (error) {
      debugPrint(
        'Circle: could not encrypt the stored circle yet; keeping it as is '
        'and retrying next launch ($error)',
      );
    }
  }

  /// Looks for earlier copies of a circle: ones set aside by Start fresh and
  /// the backup key (where 1.9.0 kept an encrypted circle it could not open).
  /// Each is tried with every key on this device.
  Future<void> _scanCopies(SharedPreferences prefs) async {
    final names = prefs.getKeys().where(_isCopyKey).toList()..sort();
    final recoverable = <RecoverableCircle>[];
    var unopenable = 0;
    for (final name in names) {
      final raw = prefs.getString(name);
      if (raw == null || raw.isEmpty) continue;
      try {
        var json = raw;
        if (CircleCrypto.isEncrypted(raw)) {
          json = await CircleCrypto.decrypt(raw, await _keyStore.keyFor(raw));
        }
        recoverable.add(RecoverableCircle._(name, _decodePeople(json)));
      } on Object {
        unopenable++;
      }
    }
    _recoverable = recoverable;
    _unopenableCopies = unopenable;
  }

  static bool _isCopyKey(String name) =>
      name.startsWith(_lockedPrefix) ||
      name == _backupKey ||
      name.startsWith('${_backupKey}_');

  /// Leave a locked circle behind and continue with an empty one, or with
  /// [restore] (people read from a backup or a recovered copy). The locked
  /// data is moved, never deleted: it is kept under a timestamped key and
  /// offered back if a key on this device opens it later. If saving the
  /// restored people fails, the locked circle is put back as it was.
  Future<void> startFresh({List<Person>? restore}) =>
      _enqueue(() => _setAsideAndReplace(restore));

  /// Moves whatever is stored aside, then saves [restore] (or starts empty).
  Future<void> _setAsideAndReplace(List<Person>? restore) async {
    await init();
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final stored = prefs.getString(_storageKey);
    String? aside;
    if (stored != null && stored.isNotEmpty) {
      aside = '$_lockedPrefix${DateTime.now().microsecondsSinceEpoch}';
      if (!await prefs.setString(aside, stored) ||
          prefs.getString(aside) != stored) {
        throw StateError('could not set the stored circle aside');
      }
      if (!await prefs.remove(_storageKey)) {
        throw StateError('could not clear the stored circle');
      }
    }
    final problem = _problem;
    _problem = null;
    try {
      if (restore != null) {
        await _commit(List<Person>.from(restore), selected: null);
      } else {
        _people = [];
        _selectedPerson = null;
      }
    } on Object {
      _problem = problem;
      // Put the circle back. The set-aside copy is removed only once the
      // original is confirmed back in place; otherwise it stays as a copy.
      if (aside != null &&
          await prefs.setString(_storageKey, stored!) &&
          prefs.getString(_storageKey) == stored) {
        await prefs.remove(aside);
      }
      rethrow;
    }
    await _scanCopies(prefs);
    notifyListeners();
  }

  /// Replace the circle with a recovered copy, then remove that copy. The
  /// current circle, open or locked, is set aside first (as with
  /// [startFresh]) and offered back under Recovered data.
  Future<void> restoreCopy(RecoverableCircle copy) => _enqueue(() async {
    await _setAsideAndReplace(copy.people);
    await _dropCopy(copy);
  });

  /// What merging [copy] would do, for the confirmation dialog.
  MergePlan planMerge(RecoverableCircle copy) => _planMerge(_people, copy);

  static MergePlan _planMerge(List<Person> current, RecoverableCircle copy) {
    final byId = {for (final person in current) person.id: person};
    var nextId = [
      ...current,
      ...copy.people,
    ].fold<int>(0, (maxId, person) => max(maxId, person.id));
    final add = <Person>[];
    var identical = 0;
    var renumbered = 0;
    for (final person in copy.people) {
      final existing = byId[person.id];
      if (existing == null) {
        add.add(person);
        byId[person.id] = person;
      } else if (jsonEncode(existing.toJson()) == jsonEncode(person.toJson())) {
        identical++;
      } else {
        // Same id, different details: keep both, the incoming one under a
        // new id.
        final moved = Person.fromJson({...person.toJson(), 'id': ++nextId});
        add.add(moved);
        byId[moved.id] = moved;
        renumbered++;
      }
    }
    return MergePlan._(add, identical: identical, renumbered: renumbered);
  }

  /// Adds the people from a recovered copy to the circle: new ids as they
  /// are, clashing ids with different details under a new id, identical
  /// people once. The copy is removed only when every person in it was added
  /// or was already identical in the circle.
  Future<MergePlan> mergeCopy(RecoverableCircle copy) => _enqueue(() async {
    await init();
    final plan = _planMerge(_people, copy);
    await _commit([..._people, ...plan.add], selected: _selectedPerson);
    if (plan.add.length + plan.identical == copy.people.length) {
      await _dropCopy(copy);
    }
    return plan;
  });

  Future<void> _dropCopy(RecoverableCircle copy) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(copy.key);
    await _scanCopies(prefs);
    notifyListeners();
  }

  /// Runs writes one at a time, in order. Each builds its change from the
  /// circle as the previous write left it, so concurrent saves never drop
  /// each other's changes.
  Future<T> _enqueue<T>(Future<T> Function() write) {
    final result = _writes.then((_) => write());
    _writes = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Saves [people] and only then makes them the circle in memory, so a
  /// failed save leaves the app showing what is actually stored.
  Future<void> _commit(List<Person> people, {required Person? selected}) async {
    await _persist(people);
    _people = people;
    _selectedPerson = selected;
    notifyListeners();
  }

  Future<void> _persist(List<Person> people) async {
    await init();
    if (!_isInitialized) {
      throw StateError('Circle has not finished loading.');
    }
    if (_problem != null) {
      // Never replace a circle that could not be read.
      throw StateError('Circle is locked; the stored circle was not changed.');
    }
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final jsonString = jsonEncode(people.map((p) => p.toJson()).toList());
    final encrypted = await CircleCrypto.encrypt(
      jsonString,
      await _keyStore.keyForWriting(),
    );
    if (!await prefs.setString(_storageKey, encrypted)) {
      throw StateError('Circle could not be saved.');
    }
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

  /// Saves [person]. The circle in memory changes only once it is stored; on
  /// failure this throws and nothing changes.
  Future<void> savePerson(Person person) => _enqueue(() async {
    await init();
    final next = List<Person>.from(_people);
    final index = next.indexWhere((p) => p.id == person.id);
    if (index >= 0) {
      next[index] = person;
    } else {
      next.add(person);
    }
    await _commit(next, selected: person);
  });

  Future<void> deletePerson(int id) => _enqueue(() async {
    await init();
    final next = _people.where((p) => p.id != id).toList();
    await _commit(
      next,
      selected: _selectedPerson?.id == id ? null : _selectedPerson,
    );
  });

  /// Saves a quick-add line: new people are added and people already in the
  /// circle get its dated note. On failure this throws and nothing changes.
  Future<void> quickAdd(QuickAddLine line, List<QuickAddEntry> entries) =>
      _enqueue(() async {
        await init();
        final next = applyQuickAdd(
          _people,
          entries,
          line: line,
          today: _clock.today,
        );
        final selectedId = _selectedPerson?.id;
        await _commit(
          next,
          selected: selectedId == null
              ? null
              : next.where((person) => person.id == selectedId).firstOrNull,
        );
      });

  /// Apply queued MCP changes. MCP never edits Circle directly; the app does,
  /// so a person can review the result. Invalid requests are skipped and stay
  /// queued rather than being silently dropped.
  Future<McpApplyResult> applyMcpChanges(List<CircleMcpChange> changes) =>
      _enqueue(() => _applyMcpChanges(changes));

  Future<McpApplyResult> _applyMcpChanges(List<CircleMcpChange> changes) async {
    await init();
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
      final selectedId = _selectedPerson?.id;
      await _commit(
        next,
        selected: selectedId == null
            ? null
            : next.where((person) => person.id == selectedId).firstOrNull,
      );
    }
    return McpApplyResult(appliedIds: applied, skippedIds: skipped);
  }

  /// Replace the whole circle from a backup. The backup is decoded and
  /// validated before this is called; the current key is overwritten only after
  /// the new list is ready.
  Future<void> replacePeople(List<Person> people) =>
      _enqueue(() => _replacePeople(people));

  Future<void> _replacePeople(List<Person> people) async {
    await init();
    final next = List<Person>.from(people);
    final selectedId = _selectedPerson?.id;
    await _commit(
      next,
      selected: next.any((person) => person.id == selectedId)
          ? _selectedPerson
          : null,
    );
  }

  /// Remove every local person, every stored or set-aside copy of the circle,
  /// and the encryption keys (consumer deletion).
  Future<void> clearAll() => _enqueue(_clearAll);

  Future<void> _clearAll() async {
    await init();
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(_stagingKey);
    for (final key in prefs.getKeys().where(_isCopyKey).toList()) {
      await prefs.remove(key);
    }
    Object? keysLeft;
    try {
      await _keyStore.deleteAllKeys();
    } on Object catch (error) {
      // The circle and its copies are gone either way; say so to the caller.
      keysLeft = error;
    }
    _people = [];
    _selectedPerson = null;
    _problem = null;
    _recoverable = [];
    _unopenableCopies = 0;
    notifyListeners();
    if (keysLeft != null) throw keysLeft;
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

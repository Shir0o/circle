import 'dart:math';

import 'life_stage.dart';
import 'person.dart';
import 'title_case.dart';

/// One quick-add line, such as
/// `Mario from Santa Ana, Leo from Tustin @ Costco - talked about NACT`.
///
/// Names are separated by commas, and each can be followed by `from` and the
/// city that person lives in. The place they were met follows `@`, and the
/// note follows a dash with a space on each side (so `Mary-Jane` stays one
/// name). The cities, the place and the note are all optional.
class QuickAddLine {
  const QuickAddLine({required this.people, this.place = '', this.note = ''});

  /// Each typed name with the city after it, or an empty city.
  final List<({String name, String city})> people;

  /// Where they were met. It goes in the note, never in a person's location.
  final String place;
  final String note;

  Iterable<String> get names => people.map((person) => person.name);

  static final RegExp _noteDash = RegExp(r'\s[-\u2013\u2014]\s');
  static final RegExp _nameSeparator = RegExp(r'[,\n]');
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _fromCity = RegExp(
    r'^(.+?) from(?: (.+))?$',
    caseSensitive: false,
  );

  factory QuickAddLine.parse(String input) {
    var rest = input.trim();
    var note = '';
    final dash = _noteDash.firstMatch(rest);
    if (dash != null) {
      note = rest.substring(dash.end).trim();
      rest = rest.substring(0, dash.start);
    }
    var place = '';
    final at = rest.indexOf('@');
    if (at >= 0) {
      place = rest.substring(at + 1).trim().replaceAll(_spaces, ' ');
      rest = rest.substring(0, at);
    }
    final people = rest
        .split(_nameSeparator)
        .map((name) => name.trim().replaceAll(_spaces, ' '))
        .where((name) => name.isNotEmpty)
        .map(_splitCity)
        .toList();
    return QuickAddLine(people: people, place: place, note: note);
  }

  static ({String name, String city}) _splitCity(String typed) {
    final match = _fromCity.firstMatch(typed);
    if (match == null) return (name: typed, city: '');
    return (name: match[1]!, city: match[2] ?? '');
  }

  /// The dated line added to each person's notes, or empty when the line has
  /// neither a place nor a note: `2026-12-19 · Costco Santa Ana · talked`.
  String noteLine(DateTime day) {
    if (place.isEmpty && note.isEmpty) return '';
    final date =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return [date, if (place.isNotEmpty) place, if (note.isNotEmpty) note]
        .join(' · ');
  }
}

/// Who one typed name stands for: someone already in the circle, a new
/// person, or still unsure because more than one person matches.
class QuickAddEntry {
  const QuickAddEntry({
    required this.typed,
    required this.candidates,
    this.city = '',
    this.person,
    this.isNew = false,
  });

  /// The name as typed, without the city.
  final String typed;

  /// The city typed after the name, or empty.
  final String city;

  /// People in the circle the typed name could mean.
  final List<Person> candidates;

  /// The person this name was matched to, when it is someone already there.
  final Person? person;

  /// Whether this name becomes a new person.
  final bool isNew;

  bool get isUnsure => person == null && !isNew;

  /// Whether saving fills in the city of someone already in the circle. A
  /// location they already have is never replaced.
  bool get addsCity =>
      city.isNotEmpty && person != null && person!.location.isEmpty;

  /// Whether the typed city differs from the location the person keeps.
  bool get keepsOtherCity =>
      city.isNotEmpty &&
      person != null &&
      person!.location.isNotEmpty &&
      _key(person!.location) != _key(city);

  /// The name a new person would be saved under.
  String get newName => titleCase(typed);

  /// The key a choice made by hand is kept under in `picks`.
  String get pickKey => _key(typed);
}

String _key(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// People a typed name could mean: everyone whose full name matches it, or,
/// when nobody does, everyone whose name starts with it (`Kaylee` finds
/// `Kaylee Fernandez`).
List<Person> quickAddCandidates(String typed, List<Person> people) {
  final want = _key(typed);
  if (want.isEmpty) return const [];
  final exact = people.where((p) => _key(p.name) == want).toList();
  if (exact.isNotEmpty) return exact;
  return people.where((p) => _key(p.name).startsWith('$want ')).toList();
}

/// Matches each name in [line] against [people]. A name with one match is
/// that person, a name with none is a new person, and a name with several
/// stays unsure until it is picked. [picks] holds choices made by hand, by
/// the typed name in lower case: a person's id, or null for a new person.
List<QuickAddEntry> matchQuickAdd(
  QuickAddLine line,
  List<Person> people, {
  Map<String, int?> picks = const {},
}) {
  return [
    for (final (:name, :city) in line.people)
      _entryFor(name, city, quickAddCandidates(name, people), picks),
  ];
}

QuickAddEntry _entryFor(
  String typed,
  String city,
  List<Person> candidates,
  Map<String, int?> picks,
) {
  final pickKey = _key(typed);
  if (picks.containsKey(pickKey)) {
    final id = picks[pickKey];
    if (id == null) {
      return QuickAddEntry(
        typed: typed,
        city: city,
        candidates: candidates,
        isNew: true,
      );
    }
    final picked = candidates.where((p) => p.id == id).firstOrNull;
    if (picked != null) {
      return QuickAddEntry(
        typed: typed,
        city: city,
        candidates: candidates,
        person: picked,
      );
    }
  }
  if (candidates.isEmpty) {
    return QuickAddEntry(
      typed: typed,
      city: city,
      candidates: candidates,
      isNew: true,
    );
  }
  if (candidates.length == 1) {
    return QuickAddEntry(
      typed: typed,
      city: city,
      candidates: candidates,
      person: candidates.single,
    );
  }
  return QuickAddEntry(typed: typed, city: city, candidates: candidates);
}

/// The circle after saving [entries]: new people are added with their city as
/// their location and the dated note line as their notes, and people already
/// there get the note line added to their notes (and the city as their
/// location when they have none). Unsure entries are skipped.
List<Person> applyQuickAdd(
  List<Person> people,
  List<QuickAddEntry> entries, {
  required QuickAddLine line,
  required DateTime today,
}) {
  final next = List<Person>.from(people);
  final noteLine = line.noteLine(today);
  var nextId = next.fold<int>(0, (maxId, person) => max(maxId, person.id));
  final noted = <int>{};

  for (final entry in entries) {
    final match = entry.person;
    if (entry.isNew) {
      next.add(
        Person(
          id: ++nextId,
          name: entry.newName,
          // The same stage the Add form starts on.
          stage: LifeStage.college,
          location: entry.city,
          notes: noteLine,
        ),
      );
    } else if (match != null) {
      final index = next.indexWhere((p) => p.id == match.id);
      if (index < 0) continue;
      final current = next[index];
      final notes = current.notes.trimRight();
      final addNote = noteLine.isNotEmpty && noted.add(match.id);
      next[index] = current.copyWith(
        location: current.location.isEmpty ? entry.city : null,
        notes: addNote
            ? (notes.isEmpty ? noteLine : '$notes\n$noteLine')
            : null,
      );
    }
  }
  return next;
}

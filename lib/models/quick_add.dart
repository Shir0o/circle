import 'dart:math';

import 'life_stage.dart';
import 'person.dart';
import 'title_case.dart';

/// One quick-add line, such as
/// `Mario, Brittney, Kaylee @ Costco Santa Ana - talked about NACT`.
///
/// Names are separated by commas, the place follows `@`, and the note follows
/// a dash with a space on each side (so `Mary-Jane` stays one name). The place
/// and the note are both optional.
class QuickAddLine {
  const QuickAddLine({required this.names, this.place = '', this.note = ''});

  final List<String> names;
  final String place;
  final String note;

  static final RegExp _noteDash = RegExp(r'\s[-\u2013\u2014]\s');
  static final RegExp _nameSeparator = RegExp(r'[,\n]');
  static final RegExp _spaces = RegExp(r'\s+');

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
    final names = rest
        .split(_nameSeparator)
        .map((name) => name.trim().replaceAll(_spaces, ' '))
        .where((name) => name.isNotEmpty)
        .toList();
    return QuickAddLine(names: names, place: place, note: note);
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
    this.person,
    this.isNew = false,
  });

  /// The name as typed.
  final String typed;

  /// People in the circle the typed name could mean.
  final List<Person> candidates;

  /// The person this name was matched to, when it is someone already there.
  final Person? person;

  /// Whether this name becomes a new person.
  final bool isNew;

  bool get isUnsure => person == null && !isNew;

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
    for (final typed in line.names)
      _entryFor(typed, quickAddCandidates(typed, people), picks),
  ];
}

QuickAddEntry _entryFor(
  String typed,
  List<Person> candidates,
  Map<String, int?> picks,
) {
  final pickKey = _key(typed);
  if (picks.containsKey(pickKey)) {
    final id = picks[pickKey];
    if (id == null) {
      return QuickAddEntry(typed: typed, candidates: candidates, isNew: true);
    }
    final picked = candidates.where((p) => p.id == id).firstOrNull;
    if (picked != null) {
      return QuickAddEntry(typed: typed, candidates: candidates, person: picked);
    }
  }
  if (candidates.isEmpty) {
    return QuickAddEntry(typed: typed, candidates: candidates, isNew: true);
  }
  if (candidates.length == 1) {
    return QuickAddEntry(
      typed: typed,
      candidates: candidates,
      person: candidates.single,
    );
  }
  return QuickAddEntry(typed: typed, candidates: candidates);
}

/// The circle after saving [entries]: new people are added with the place as
/// their location and the dated note line as their notes, and people already
/// there get the note line added to their notes (and the place as their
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
  final updated = <int>{};

  for (final entry in entries) {
    final match = entry.person;
    if (entry.isNew) {
      next.add(
        Person(
          id: ++nextId,
          name: entry.newName,
          // The same stage the Add form starts on.
          stage: LifeStage.college,
          location: line.place,
          notes: noteLine,
        ),
      );
    } else if (match != null && noteLine.isNotEmpty && updated.add(match.id)) {
      final index = next.indexWhere((p) => p.id == match.id);
      if (index < 0) continue;
      final current = next[index];
      final notes = current.notes.trimRight();
      next[index] = current.copyWith(
        location: current.location.isEmpty ? line.place : null,
        notes: notes.isEmpty ? noteLine : '$notes\n$noteLine',
      );
    }
  }
  return next;
}

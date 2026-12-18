import 'life_stage.dart';
import 'month_names.dart';

class Person {
  final int id;
  final String name;
  final LifeStage stage;
  final int? bMonth;
  final int? bDay;
  final int? bYear;

  /// True when an age-only birth year is a guess rather than a stated age.
  final bool ageEstimated;
  final String year;
  final String major;
  final String school;
  final String grade;
  final String occupation;
  final String location;
  final List<String> interests;
  final List<String> dietary;
  final String howKnow;
  final String notes;

  Person({
    required this.id,
    required this.name,
    required this.stage,
    this.bMonth,
    this.bDay,
    this.bYear,
    this.ageEstimated = false,
    this.year = '',
    this.major = '',
    this.school = '',
    this.grade = '',
    this.occupation = '',
    this.location = '',
    this.interests = const [],
    this.dietary = const [],
    this.howKnow = '',
    this.notes = '',
  });

  String get initials {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words[0][0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  /// Whether this person has any birthday recorded. A birthday may still be
  /// day-less (month and year known, day unknown).
  bool get hasBirthday => bMonth != null;

  /// Human-readable birthday: `March 12, 1990` for a full date, `March 1990`
  /// for a day-less birthday, or null when no birthday is recorded.
  String? get birthdayLabel {
    final month = bMonth;
    if (month == null) return null;
    final monthName = monthNames[month - 1];
    final day = bDay;
    final year = bYear;
    if (day == null) return year == null ? monthName : '$monthName $year';
    return year == null ? '$monthName $day' : '$monthName $day, $year';
  }

  int? getAge({required DateTime referenceDate}) {
    final year = bYear;
    if (year == null) return null;
    final month = bMonth;
    // Age-only people store an estimated birth year; they turn a year older
    // every calendar year because no birthday month/day is known.
    if (month == null) return referenceDate.year - year;
    var age = referenceDate.year - year;
    final day = bDay;
    if (day == null) {
      // No day known: fall back to month precision.
      if (referenceDate.month < month) age--;
    } else if (referenceDate.month < month ||
        (referenceDate.month == month && referenceDate.day < day)) {
      age--;
    }
    return age;
  }

  /// Whether the shown age is an estimate: only age-only people (no birthday
  /// month) can be flagged, since a birthday pins the age down.
  bool get isAgeEstimate => ageEstimated && bMonth == null && bYear != null;

  String subLine({required DateTime referenceDate}) {
    if (stage == LifeStage.kids) {
      final a = getAge(referenceDate: referenceDate);
      final parts = <String>[];
      if (a != null) parts.add(isAgeEstimate ? 'Age ~$a (est.)' : 'Age $a');
      if (grade.isNotEmpty) parts.add(grade);
      return parts.join(' · ');
    } else if (stage == LifeStage.teens) {
      final parts = [
        if (grade.isNotEmpty) grade,
        if (school.isNotEmpty) school,
      ];
      return parts.join(' · ');
    } else if (stage == LifeStage.college) {
      final parts = [
        if (year.isNotEmpty) year,
        if (major.isNotEmpty) major,
        if (school.isNotEmpty) school,
      ];
      return parts.join(' · ');
    } else {
      return occupation.isNotEmpty ? occupation : 'Working';
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'stage': stage.serialized,
      'bMonth': bMonth,
      'bDay': bDay,
      'bYear': bYear,
      'ageEstimated': ageEstimated,
      'year': year,
      'major': major,
      'school': school,
      'grade': grade,
      'occupation': occupation,
      'location': location,
      'interests': interests,
      'dietary': dietary,
      'howKnow': howKnow,
      'notes': notes,
    };
  }

  factory Person.fromJson(Map<String, dynamic> json) {
    return Person(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      stage: LifeStage.fromStorage(json['stage'] as String?),
      bMonth: json['bMonth'] as int?,
      bDay: json['bDay'] as int?,
      bYear: json['bYear'] as int?,
      ageEstimated: json['ageEstimated'] as bool? ?? false,
      year: json['year'] as String? ?? '',
      major: json['major'] as String? ?? '',
      school: json['school'] as String? ?? '',
      grade: json['grade'] as String? ?? '',
      occupation: json['occupation'] as String? ?? '',
      location: json['location'] as String? ?? '',
      interests:
          (json['interests'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      dietary:
          (json['dietary'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      howKnow: json['howKnow'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
    );
  }

  Person copyWith({
    int? id,
    String? name,
    LifeStage? stage,
    int? bMonth,
    int? bDay,
    int? bYear,
    bool? ageEstimated,
    String? year,
    String? major,
    String? school,
    String? grade,
    String? occupation,
    String? location,
    List<String>? interests,
    List<String>? dietary,
    String? howKnow,
    String? notes,
  }) {
    return Person(
      id: id ?? this.id,
      name: name ?? this.name,
      stage: stage ?? this.stage,
      bMonth: bMonth ?? this.bMonth,
      bDay: bDay ?? this.bDay,
      bYear: bYear ?? this.bYear,
      ageEstimated: ageEstimated ?? this.ageEstimated,
      year: year ?? this.year,
      major: major ?? this.major,
      school: school ?? this.school,
      grade: grade ?? this.grade,
      occupation: occupation ?? this.occupation,
      location: location ?? this.location,
      interests: interests ?? this.interests,
      dietary: dietary ?? this.dietary,
      howKnow: howKnow ?? this.howKnow,
      notes: notes ?? this.notes,
    );
  }
}

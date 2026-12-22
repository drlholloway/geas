import 'local_date.dart';
import 'tracker.dart';

final _minutes = RegExp(r'^(\d+(?:\.\d+)?)min$', caseSensitive: false);
final _set = RegExp(
  r'^(?:(\d{1,2})x)?(\d{1,4})(?:@(\d+(?:\.\d+)?)(?:lbs?|kg)?)?$',
  caseSensitive: false,
);
final _space = RegExp(r'\s+');

/// One set of a strength exercise: how many repetitions, and the weight if
/// there was one (in the log's unit).
class ExerciseSet {
  const ExerciseSet(this.reps, [this.weight]);

  final int reps;
  final double? weight;

  @override
  bool operator ==(Object other) =>
      other is ExerciseSet && other.reps == reps && other.weight == weight;

  @override
  int get hashCode => Object.hash(reps, weight);

  @override
  String toString() =>
      weight == null ? '1x$reps' : '$reps@${formatAmount(weight!)}';
}

/// One entry of an exercise log: a body line such as
/// `- 2026-12-22T17:30:00-06:00 30min Walk` or
/// `- 2026-12-22T18:00:00-06:00 Squat 5@135 3x5@225 felt strong`.
///
/// A first word like `30min` is how long it took. Then the name, up to the
/// first set. A set is `reps@weight`, or `sets x reps` with or without a
/// weight: `5@135`, `3x5@225`, `3x8`. Anything after the sets is a note.
class ExerciseEntry {
  const ExerciseEntry(
    this.entry, {
    required this.name,
    this.minutes,
    this.sets = const [],
    this.note,
  });

  /// Reads [entry]'s text.
  factory ExerciseEntry.of(TrackerEntry entry) {
    final parsed = parseExercise(entry.note ?? '');
    return ExerciseEntry(
      entry,
      name: parsed.name,
      minutes: parsed.minutes,
      sets: parsed.sets,
      note: parsed.note,
    );
  }

  /// The line in the tracker, with its time.
  final TrackerEntry entry;

  /// The activity or exercise; empty if none was written.
  final String name;

  /// How long it took, or null.
  final double? minutes;

  /// Each set done, in order; empty for an activity without sets.
  final List<ExerciseSet> sets;
  final String? note;

  DateTime get at => entry.at;

  /// The weight moved: reps times weight, over the sets that have one.
  double get volume => sets.fold(0, (sum, s) => sum + s.reps * (s.weight ?? 0));

  /// The heaviest set's weight, or null if none has one.
  double? get topWeight => sets.fold<double?>(
        null,
        (top, s) => s.weight == null || (top != null && top >= s.weight!)
            ? top
            : s.weight,
      );
}

/// Splits the text of an exercise entry into its parts.
({double? minutes, String name, List<ExerciseSet> sets, String? note})
    parseExercise(String text) {
  final words = text.trim().split(_space)..removeWhere((w) => w.isEmpty);
  double? minutes;
  var i = 0;
  if (words.isNotEmpty) {
    final m = _minutes.firstMatch(words.first);
    if (m != null) {
      minutes = double.parse(m[1]!);
      i = 1;
    }
  }
  final name = <String>[];
  for (; i < words.length && _parseSets(words[i]) == null; i++) {
    name.add(words[i]);
  }
  final sets = <ExerciseSet>[];
  for (; i < words.length; i++) {
    final found = _parseSets(words[i]);
    if (found == null) break;
    sets.addAll(found);
  }
  final note = words.skip(i).join(' ');
  return (
    minutes: minutes,
    name: name.join(' '),
    sets: List.unmodifiable(sets),
    note: note.isEmpty ? null : note,
  );
}

/// The sets one word stands for, or null if it isn't a set. A bare number
/// isn't one: it needs an `x` or an `@`.
List<ExerciseSet>? _parseSets(String word) {
  final m = _set.firstMatch(word);
  if (m == null || (m[1] == null && m[3] == null)) return null;
  final count = m[1] == null ? 1 : int.parse(m[1]!);
  final reps = int.parse(m[2]!);
  if (count < 1 || reps < 1) return null;
  final weight = m[3] == null ? null : double.parse(m[3]!);
  return List.filled(count, ExerciseSet(reps, weight));
}

/// [sets] as written in the file, runs of the same set together:
/// `5@135 3x5@225`.
String setsText(List<ExerciseSet> sets) => [
      for (final (count, set) in _runs(sets))
        '${count > 1 || set.weight == null ? '${count}x' : ''}${set.reps}'
            '${set.weight == null ? '' : '@${formatAmount(set.weight!)}'}',
    ].join(' ');

/// [sets] in words, with weights in [unit]: `5 @ 135 lb · 3×5 @ 225 lb`.
String setsLabel(List<ExerciseSet> sets, String unit) => [
      for (final (count, set) in _runs(sets))
        '${count > 1 || set.weight == null ? '$count×' : ''}${set.reps}'
            '${set.weight == null ? '' : ' @ ${formatAmount(set.weight!)} $unit'}',
    ].join(' · ');

List<(int, ExerciseSet)> _runs(List<ExerciseSet> sets) {
  final runs = <(int, ExerciseSet)>[];
  for (final set in sets) {
    // The file form holds at most 99 of the same set in one word.
    if (runs.isNotEmpty && runs.last.$2 == set && runs.last.$1 < 99) {
      runs.last = (runs.last.$1 + 1, set);
    } else {
      runs.add((1, set));
    }
  }
  return runs;
}

/// The text of an exercise entry, as [parseExercise] reads it.
String exerciseText(
  String name, {
  double? minutes,
  List<ExerciseSet> sets = const [],
  String? note,
}) =>
    [
      if (minutes != null) '${formatAmount(minutes)}min',
      ...name.trim().split(_space).where((w) => w.isNotEmpty),
      if (sets.isNotEmpty) setsText(sets),
      // A note only reads back as one after the sets.
      if (sets.isNotEmpty)
        ...?note?.trim().split(_space).where((w) => w.isNotEmpty),
    ].join(' ');

/// The unit an exercise log's weights are in: its `unit`, or pounds.
String weightUnit(Tracker tracker) => tracker.unit ?? 'lb';

/// Every entry of the exercise log [tracker], oldest first.
List<ExerciseEntry> exerciseEntries(Tracker tracker) =>
    [for (final entry in tracker.entries) ExerciseEntry.of(entry)];

/// How much exercise: how long in all, how many sets, and the weight moved
/// (reps times weight).
typedef ExerciseTotal = ({double minutes, int sets, double volume});

ExerciseTotal _total(Iterable<ExerciseEntry> entries) => (
      minutes: entries.fold(0.0, (sum, e) => sum + (e.minutes ?? 0)),
      sets: entries.fold(0, (sum, e) => sum + e.sets.length),
      volume: entries.fold(0.0, (sum, e) => sum + e.volume),
    );

/// The exercise done on one day.
typedef ExerciseDay = ({
  LocalDate day,
  List<ExerciseEntry> entries,
  ExerciseTotal total,
});

/// The exercise log [tracker] a day at a time, newest day first, each
/// day's entries in time order. Days are the device's.
List<ExerciseDay> exerciseDays(Tracker tracker) {
  final days = <LocalDate, List<ExerciseEntry>>{};
  for (final entry in exerciseEntries(tracker)) {
    (days[LocalDate.of(entry.at.toLocal())] ??= []).add(entry);
  }
  return [
    for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a)))
      (day: day, entries: days[day]!, total: _total(days[day]!)),
  ];
}

/// [total] in words: `45 min · 12 sets · 9450 lb lifted`. Empty if there
/// are no minutes or sets.
String exerciseLabel(ExerciseTotal total, String unit) => [
      if (total.minutes > 0) '${formatAmount(total.minutes)} min',
      if (total.sets > 0) '${total.sets} ${total.sets == 1 ? 'set' : 'sets'}',
      if (total.volume > 0) '${formatAmount(total.volume)} $unit lifted',
    ].join(' · ');

/// The minutes of exercise on each of the [days] days ending today, oldest
/// first.
List<double> dailyMinutes(Tracker tracker, DateTime now, {int days = 14}) {
  final today = LocalDate.of(now.toLocal());
  final minutes = List.filled(days, 0.0);
  for (final entry in exerciseEntries(tracker)) {
    final age = _daysBetween(LocalDate.of(entry.at.toLocal()), today);
    if (age >= 0 && age < days) {
      minutes[days - 1 - age] += entry.minutes ?? 0;
    }
  }
  return minutes;
}

/// An exercise log's totals, as of a moment.
class ExerciseStats {
  const ExerciseStats._(this.today, this.week, this.activeDays);

  factory ExerciseStats.of(Tracker tracker, DateTime now) {
    final today = LocalDate.of(now.toLocal());
    final week = [
      for (final d in exerciseDays(tracker))
        if (_daysBetween(d.day, today) case >= 0 && < 7) d,
    ];
    return ExerciseStats._(
      _total([
        for (final d in week)
          if (d.day == today) ...d.entries,
      ]),
      _total([for (final d in week) ...d.entries]),
      week.length,
    );
  }

  /// The totals for today, and for the 7 days ending today.
  final ExerciseTotal today, week;

  /// How many of those 7 days have anything logged.
  final int activeDays;
}

/// The different exercises logged in [tracker], most recent first, each as
/// it was last logged: for offering what's been done before, with its
/// sets. Names differing only in case are the same exercise.
List<ExerciseEntry> knownExercises(Tracker tracker) {
  final seen = <String>{};
  return [
    for (final entry in exerciseEntries(tracker).reversed)
      if (entry.name.isNotEmpty && seen.add(entry.name.toLowerCase())) entry,
  ];
}

/// The entries of [tracker] that lifted more than any earlier entry of the
/// same exercise: its personal bests. The first time an exercise is logged
/// doesn't count.
Set<TrackerEntry> personalBests(Tracker tracker) {
  final top = <String, double>{};
  final bests = <TrackerEntry>{};
  for (final entry in exerciseEntries(tracker)) {
    final weight = entry.topWeight;
    if (weight == null) continue;
    final key = entry.name.toLowerCase();
    final before = top[key];
    if (before != null && weight > before) bests.add(entry.entry);
    if (before == null || weight > before) top[key] = weight;
  }
  return Set.identity()..addAll(bests);
}

int _daysBetween(LocalDate a, LocalDate b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

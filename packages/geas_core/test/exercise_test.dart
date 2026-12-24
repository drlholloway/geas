import 'package:geas_core/geas_core.dart';
import 'package:test/test.dart';

/// A local time on November [day], 2026.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 11, day, hour, minute);

void main() {
  final gym =
      newTracker('Exercise', const [], kind: TrackerKind.exercise, unit: 'lb');

  group('entries', () {
    test('an activity and how long it took', () {
      final walk = parseExercise('30min Evening walk');
      expect(walk.minutes, 30);
      expect(walk.name, 'Evening walk');
      expect(walk.sets, isEmpty);
      expect(walk.note, isNull);
      expect(parseExercise('Yoga').name, 'Yoga');
      expect(parseExercise('Yoga').minutes, isNull);
      expect(parseExercise('').name, '');
    });

    test('a strength exercise with its sets, then a note', () {
      final squat = parseExercise('Back squat 5@135 3x5@225lb felt strong');
      expect(squat.name, 'Back squat');
      expect(squat.sets, const [
        ExerciseSet(5, 135),
        ExerciseSet(5, 225),
        ExerciseSet(5, 225),
        ExerciseSet(5, 225),
      ]);
      expect(squat.note, 'felt strong');
      expect(parseExercise('Pull-up 3x8').sets,
          List.filled(3, const ExerciseSet(8)));
      expect(parseExercise('20min Plank 2X60 1x45@22.5kg').sets, const [
        ExerciseSet(60),
        ExerciseSet(60),
        ExerciseSet(45, 22.5),
      ]);
    });

    test('a bare number is part of the name, not a set', () {
      final run = parseExercise('25min Run 5 km');
      expect(run.name, 'Run 5 km');
      expect(run.sets, isEmpty);
      expect(parseExercise('Row 0x5').sets, isEmpty);
    });

    test('written text reads back the same, runs of a set together', () {
      const sets = [
        ExerciseSet(5, 135),
        ExerciseSet(5, 225),
        ExerciseSet(5, 225),
        ExerciseSet(8),
        ExerciseSet(8),
        ExerciseSet(6),
      ];
      expect(setsText(sets), '5@135 2x5@225 2x8 1x6');
      expect(setsLabel(sets, 'lb'), '5 @ 135 lb · 2×5 @ 225 lb · 2×8 · 1×6');
      final text =
          exerciseText(' Back  squat ', minutes: 12.5, sets: sets, note: 'ok');
      expect(text, '12.5min Back squat 5@135 2x5@225 2x8 1x6 ok');
      final read = parseExercise(text);
      expect(read.name, 'Back squat');
      expect(read.minutes, 12.5);
      expect(read.sets, sets);
      expect(read.note, 'ok');
      expect(exerciseText('Walk', minutes: 30, note: 'dropped'), '30min Walk');
    });

    test('an exercise log is a tracker file, and its unit is for weights', () {
      final log = gym.log(_at(9, 18),
          note: exerciseText('Squat', sets: const [ExerciseSet(5, 225)]));
      expect(log.encode(),
          startsWith('---\nid: exercise\nname: Exercise\nkind: exercise\n'));
      expect(log.encode(), contains('unit: lb\n'));
      expect(log.body, endsWith(' Squat 5@225\n'));
      final read = Tracker.parse(log.encode());
      expect(read.entries.single.amount, isNull);
      expect(exerciseEntries(read).single.volume, 1125);
      expect(weightUnit(read), 'lb');
      expect(weightUnit(newTracker('Runs', const [])), 'lb');
    });
  });

  group('totals', () {
    Tracker did(Tracker log, DateTime at, String text) =>
        log.log(at, note: text);
    var log = gym;
    log = did(log, _at(2, 18), 'Squat 3x5@185');
    log = did(log, _at(5, 18), 'squat 3x5@205');
    log = did(log, _at(5, 18, 20), 'Pull-up 3x8');
    log = did(log, _at(7, 7), '40min Run');
    log = did(log, _at(9, 7), '30min Walk');
    log = did(log, _at(9, 18), '15min Squat 5@135 3x5@205');
    log = did(log, _at(9, 18, 30), 'Bench 3x5@150');
    final now = _at(9, 20);

    test('days, newest first, with minutes, sets and weight moved', () {
      final days = exerciseDays(log);
      expect(days.map((d) => '${d.day}'),
          ['2026-11-09', '2026-11-07', '2026-11-05', '2026-11-02']);
      final today = days.first;
      expect(today.entries.map((e) => e.name), ['Walk', 'Squat', 'Bench']);
      expect(today.total.minutes, 45);
      expect(today.total.sets, 7);
      expect(today.total.volume, 5 * 135 + 15 * 205 + 15 * 150);
      expect(
          exerciseLabel(today.total, 'lb'), '45 min · 7 sets · 6000 lb lifted');
      expect(exerciseLabel(days[1].total, 'lb'), '40 min');
    });

    test('minutes per day, and the week', () {
      expect(dailyMinutes(log, now, days: 4), [0, 40, 0, 45]);
      final stats = ExerciseStats.of(log, now);
      expect(stats.today.minutes, 45);
      expect(stats.week.minutes, 85);
      expect(stats.week.sets, 13);
      expect(stats.activeDays, 3);
      expect(ExerciseStats.of(gym, now).activeDays, 0);
    });

    test('what has been done before, as it was last logged', () {
      final known = knownExercises(log);
      expect(known.map((e) => e.name),
          ['Bench', 'Squat', 'Walk', 'Run', 'Pull-up']);
      expect(known[1].sets.length, 4);
    });

    test('a personal best lifts more than every time before', () {
      final bests = personalBests(log);
      final entries = exerciseEntries(log);
      expect([
        for (final e in entries)
          if (bests.contains(e.entry)) '${e.name} ${e.topWeight}',
      ], [
        'squat 205.0'
      ]);
    });
  });
}

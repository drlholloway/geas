import 'package:geas_core/geas_core.dart';

import 'command.dart';
import 'context.dart';
import 'output.dart';
import 'session.dart';

/// The tracker [input] names, by id or name, ignoring case, or by the start
/// of either if only one matches.
Tracker resolveTracker(Session session, String input) {
  final trackers = session.workspace.trackers;
  final lower = input.trim().toLowerCase();
  bool named(Tracker t, bool Function(String text) test) =>
      test(t.id.toLowerCase()) || test(t.name.toLowerCase());
  final exact = trackers.where((t) => named(t, (text) => text == lower));
  if (exact.isNotEmpty) return exact.first;
  final starts = lower.isEmpty
      ? const <Tracker>[]
      : trackers.where((t) => named(t, (text) => text.startsWith(lower)));
  if (starts.length == 1) return starts.single;
  if (trackers.isEmpty) {
    throw const CliException(
        'Nothing is tracked yet. Add something with `geas health add <name>`.');
  }
  throw CliException(
      '${starts.isEmpty ? 'Nothing tracked matches' : 'More than one matches'} '
      '"$input". Tracked: ${trackers.map((t) => t.id).join(', ')}.');
}

/// How often [tracker] has been logged, as one line.
String trackerSummary(Tracker tracker, DateTime now) {
  final stats = TrackerStats.of(tracker, now);
  final since = stats.sinceLast;
  if (since == null) return 'nothing logged';
  final gap = stats.averageGap;
  if (tracker.kind == TrackerKind.food) {
    final food = FoodStats.of(tracker, now);
    final target = foodTarget(tracker);
    return [
      'logged ${spanLabel(since)} ago',
      if (!target.isEmpty)
        'today ${food.today.against(target)}'
            '${_over(food.today, target)}'
      else if (!food.today.isEmpty)
        'today ${food.today.label}'
      else
        '${stats.today} today',
      if (food.weekAverage case final average? when food.weekDays > 1)
        'a day this week ${average.label}',
    ].join(', ');
  }
  if (tracker.kind == TrackerKind.exercise) {
    final exercise = ExerciseStats.of(tracker, now);
    final unit = weightUnit(tracker);
    final today = exerciseLabel(exercise.today, unit);
    final week = exerciseLabel(exercise.week, unit);
    final days = exercise.activeDays;
    return [
      'logged ${spanLabel(since)} ago',
      today.isEmpty ? '${stats.today} today' : 'today $today',
      if (days > 0)
        'this week ${[
          '$days ${days == 1 ? 'day' : 'days'}',
          if (week.isNotEmpty) week
        ].join(' · ')}',
    ].join(', ');
  }
  return [
    '${tracker.kind.done.toLowerCase()} ${spanLabel(since)} ago',
    if (tracker.kind == TrackerKind.sensor) ...[
      if (wearDay(tracker, now) case final day?) day,
      if (gap != null) 'lasts ${spanLabel(gap)} on average',
    ] else if (tracker.unit case final unit?) ...[
      '${formatAmount(stats.amountToday!)} $unit today',
      '${oneDecimal(stats.amountPerDayWeek!)} $unit a day this week',
    ] else ...[
      '${stats.today} today',
      '${oneDecimal(stats.perDayWeek!)} a day this week',
    ],
  ].join(', ');
}

class HealthCommand extends GeasCommand {
  HealthCommand(super.context) {
    argParser
      ..addOption('kind',
          help: 'For add: med (the default), sensor for something '
              'replaced every several days, food for a food log, or '
              'exercise for an exercise log.')
      ..addOption('every',
          help: 'For add: how often it\'s meant to happen, like 12h or 10d.')
      ..addOption('unit',
          help: 'For add: what doses are measured in, like mg or units; '
              'for an exercise log, what weights are in: lb (the default) '
              'or kg.')
      ..addOption('dose',
          help: 'For add: the usual amount, in that unit, like 500.')
      ..addOption('kcal', help: 'For target: calories a day; 0 for none.')
      ..addOption('carbs', help: 'For target: grams of carbs a day.')
      ..addOption('protein', help: 'For target: grams of protein a day.')
      ..addOption('fat', help: 'For target: grams of fat a day.')
      ..addOption('number',
          abbr: 'n',
          help: 'For show: how many times to list.',
          defaultsTo: '20');
  }

  @override
  final name = 'health';

  @override
  final description = 'Show what\'s tracked (medications, CGM sensors, '
      'food, exercise) and '
      'how often each is logged, or add, reorder or remove one. Log a time with '
      '`geas log`.';

  @override
  String get invocation => 'geas health\n'
      '       geas health show <name> [-n <count>]\n'
      '       geas health add <name> [--kind med|sensor|food|exercise]\n'
      '                              [--every <interval>]\n'
      '                              [--unit <unit> [--dose <amount>]]\n'
      '       geas health target <food log> [--kcal <n>] [--carbs <g>]\n'
      '                              [--protein <g>] [--fat <g>]\n'
      '       geas health move <name> <position>\n'
      '       geas health rm <name>';

  @override
  Future<int> run() async {
    final session = await openSession();
    return switch (rest) {
      [] => _list(session),
      ['show', ...final words] when words.isNotEmpty =>
        _show(session, words.join(' ')),
      ['add', ...final words] when words.isNotEmpty =>
        _add(session, words.join(' ')),
      ['target', ...final words] when words.isNotEmpty =>
        _target(session, words.join(' ')),
      ['move', ...final words, final position] when words.isNotEmpty =>
        _move(session, words.join(' '), position),
      ['rm', ...final words] when words.isNotEmpty =>
        _remove(session, words.join(' ')),
      _ => usageException('Unknown or incomplete `geas health` command.'),
    };
  }

  Future<int> _list(Session session) async {
    await session.pull();
    final trackers = session.workspace.trackers;
    if (trackers.isEmpty) {
      out.writeln('Nothing is tracked yet. Add something with '
          '`geas health add <name>`.');
      return 0;
    }
    final now = context.clock();
    int width(String Function(Tracker t) text) =>
        trackers.fold(0, (w, t) => text(t).length > w ? text(t).length : w);
    final idWidth = width((t) => t.id), nameWidth = width((t) => t.name);
    for (final t in trackers) {
      out.writeln('  ${t.id.padRight(idWidth)}  ${t.name.padRight(nameWidth)}'
          '  ${trackerSummary(t, now)}');
    }
    return 0;
  }

  Future<int> _show(Session session, String input) async {
    final count = int.tryParse(argResults!['number'] as String);
    if (count == null || count < 1) usageException('-n takes a number.');
    await session.pull();
    final tracker = resolveTracker(session, input);
    final now = context.clock();
    final stats = TrackerStats.of(tracker, now);
    final every = tracker.every;
    out.writeln('${tracker.name} (${tracker.id}), '
        '${tracker.kind.label.toLowerCase()}'
        '${every == null ? '' : ', every ${spanLabel(every)}'}');
    if (stats.count == 0) {
      out.writeln('  Nothing logged. Log a time with '
          '`geas log ${tracker.id}`.');
      return 0;
    }
    if (tracker.kind == TrackerKind.food) return _showFood(tracker, count);
    if (tracker.kind == TrackerKind.exercise) {
      return _showExercise(tracker, count);
    }
    String rate(int n, double? perDay) => '$n (${oneDecimal(perDay!)} a day)';
    out
      ..writeln('  ${tracker.kind.done} ${_times(stats.count)} since '
          '${formatDate(LocalDate.of(stats.first!.toLocal()))}; last '
          '${spanLabel(stats.sinceLast!)} ago.')
      ..writeln('  Today ${stats.today}, 7 days '
          '${rate(stats.week, stats.perDayWeek)}, 30 days '
          '${rate(stats.month, stats.perDayMonth)}.');
    final gap = stats.averageGap, due = stats.nextDue;
    if (gap != null) out.writeln('  ${spanLabel(gap)} apart on average.');
    if (due != null) {
      out.writeln('  Next due ${formatTime(due)}'
          '${due.isBefore(now) ? ' (overdue)' : ''}.');
    }
    out.writeln();
    for (final (:entry, :gap) in entryGaps(tracker).take(count)) {
      out.writeln([
        '  ${formatTime(entry.at)}',
        if (entry.amount case final amount?)
          '${formatAmount(amount)} ${tracker.unit}',
        if (gap != null) 'after ${spanLabel(gap)}',
        if (entry.note != null) entry.note!,
      ].join('  '));
    }
    return 0;
  }

  /// A food log: the summary, then the latest [count] entries a day at a
  /// time, each day with its total.
  int _showFood(Tracker tracker, int count) {
    final target = foodTarget(tracker);
    out.writeln('  ${trackerSummary(tracker, context.clock())}.');
    if (!target.isEmpty) out.writeln('  Daily targets: ${target.label}.');
    out.writeln();
    var left = count;
    for (final day in foodDays(tracker)) {
      if (left <= 0) break;
      out.writeln('  ${formatDate(day.day)}'
          '${day.total.isEmpty ? '' : '  ${day.total.against(target)}'}'
          '${_over(day.total, target)}');
      for (final entry in day.entries.reversed.take(left)) {
        final t = entry.at.toLocal();
        out.writeln([
          '    ${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}',
          entry.what.isEmpty ? 'Something' : entry.what,
          if (!entry.nutrition.isEmpty) entry.nutrition.label,
        ].join('  '));
      }
      left -= day.entries.length;
    }
    return 0;
  }

  /// An exercise log: the summary, then the latest [count] entries a day
  /// at a time, each day with its total.
  int _showExercise(Tracker tracker, int count) {
    final now = context.clock();
    final unit = weightUnit(tracker), bests = personalBests(tracker);
    out.writeln('  ${trackerSummary(tracker, now)}.');
    if (TrackerStats.of(tracker, now).nextDue case final due?) {
      out.writeln('  Next due ${formatTime(due)}'
          '${due.isBefore(now) ? ' (overdue)' : ''}.');
    }
    out.writeln();
    var left = count;
    for (final day in exerciseDays(tracker)) {
      if (left <= 0) break;
      final total = exerciseLabel(day.total, unit);
      out.writeln('  ${formatDate(day.day)}${total.isEmpty ? '' : '  $total'}');
      for (final entry in day.entries.reversed.take(left)) {
        final t = entry.at.toLocal();
        out.writeln([
          '    ${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}',
          entry.name.isEmpty ? 'Exercise' : entry.name,
          if (entry.minutes case final minutes?) '${formatAmount(minutes)} min',
          if (entry.sets.isNotEmpty) setsLabel(entry.sets, unit),
          if (bests.contains(entry.entry)) 'new best',
          if (entry.note != null) entry.note!,
        ].join('  '));
      }
      left -= day.entries.length;
    }
    return 0;
  }

  /// Shows a food log's daily targets, or sets the ones given; 0 takes one
  /// away.
  Future<int> _target(Session session, String input) async {
    final args = argResults!;
    await session.pull();
    final tracker = resolveTracker(session, input);
    if (tracker.kind != TrackerKind.food) {
      throw CliException('${tracker.name} isn\'t a food log, so it has no '
          'daily targets.');
    }
    final now = foodTarget(tracker);
    double? number(String name, double? otherwise) {
      final text = args[name] as String?;
      if (text == null) return otherwise;
      final value = double.tryParse(text);
      if (value == null || value < 0) {
        throw CliException('--$name is a number, like 250; 0 for none.');
      }
      return value == 0 ? null : value;
    }

    final target = Nutrition(
      kcal: number('kcal', now.kcal),
      carbs: number('carbs', now.carbs),
      protein: number('protein', now.protein),
      fat: number('fat', now.fat),
    );
    final changed = target != now;
    if (changed) {
      await session.workspace
          .saveTracker(tracker.copyWith(target: targetText(target)));
    }
    out.writeln(target.isEmpty
        ? '${tracker.name} has no daily targets. Set them with `geas health '
            'target ${tracker.id} --kcal 2000`.'
        : '${tracker.name} daily targets: ${target.label}.');
    if (changed) await session.push();
    return 0;
  }

  Future<int> _add(Session session, String name) async {
    final kindText = argResults!['kind'] as String?;
    final everyText = argResults!['every'] as String?;
    final kind = TrackerKind.values
        .where((k) => k.yaml == (kindText ?? 'med').toLowerCase())
        .firstOrNull;
    if (kind == null) {
      usageException('--kind is med, sensor, food or exercise.');
    }
    if (kind == TrackerKind.food &&
        (everyText != null ||
            argResults!['unit'] != null ||
            argResults!['dose'] != null)) {
      usageException('A food log has no --every, --unit or --dose.');
    }
    if (kind == TrackerKind.exercise) {
      if (argResults!['dose'] != null) {
        usageException('An exercise log has no --dose.');
      }
      if (!const [null, 'lb', 'kg'].contains(argResults!['unit'])) {
        usageException('An exercise log\'s --unit is lb or kg.');
      }
    }
    final unit = (argResults!['unit'] as String?)?.trim();
    final doseText = argResults!['dose'] as String?;
    final dose = doseText == null ? null : double.tryParse(doseText);
    if (unit != null && (unit.isEmpty || unit.contains(RegExp(r'\s')))) {
      usageException('--unit is one word, like mg.');
    }
    if (doseText != null && (dose == null || dose <= 0)) {
      usageException('--dose is a number, like 500.');
    }
    if (dose != null && unit == null) usageException('--dose needs --unit.');
    await session.pull();
    final Tracker tracker;
    try {
      tracker = newTracker(
        name,
        session.workspace.trackers,
        kind: kind,
        every: everyText == null ? null : parseInterval(everyText),
        unit: kind == TrackerKind.exercise ? unit ?? 'lb' : unit,
        dose: dose,
      );
    } on FormatException catch (e) {
      throw CliException(e.message);
    }
    await session.workspace.saveTracker(tracker);
    out.writeln('Tracking ${tracker.name} (${tracker.id}). ${switch (kind) {
      TrackerKind.food => 'Log what you eat with `geas log ${tracker.id} '
          '<what> --kcal <n>`.',
      TrackerKind.exercise => 'Log with `geas log ${tracker.id} 30min '
          'Walk` or `geas log ${tracker.id} Squat 3x5@225`.',
      _ => 'Log a time with `geas log ${tracker.id}`.',
    }}');
    await session.push();
    return 0;
  }

  Future<int> _move(Session session, String input, String position) async {
    final place = int.tryParse(position);
    if (place == null || place < 1) {
      usageException('Give the position as a number; 1 is first.');
    }
    await session.pull();
    final tracker = resolveTracker(session, input);
    final changed =
        moveTracker(session.workspace.trackers, tracker.id, place - 1);
    for (final t in changed) {
      await session.workspace.saveTracker(t);
    }
    out.writeln(session.workspace.trackers.map((t) => t.name).join(', '));
    if (changed.isNotEmpty) await session.push();
    return 0;
  }

  Future<int> _remove(Session session, String input) async {
    await session.pull();
    final tracker = resolveTracker(session, input);
    final count = tracker.entries.length;
    if (count > 0 &&
        !context.confirm('Remove ${tracker.name} and its ${_times(count)} '
            'logged?')) {
      throw const CliException('Nothing removed.');
    }
    await session.workspace.deleteTracker(tracker.id);
    out.writeln('Removed ${tracker.name}.');
    await session.push();
    return 0;
  }
}

class LogCommand extends GeasCommand {
  LogCommand(super.context) {
    argParser
      ..addOption('at',
          help: 'When, if not now: 8am, 08:15, "yesterday 9pm" or '
              '"2026-11-14 21:00".')
      ..addOption('amount',
          help: 'How much, instead of the usual dose, for something '
              'tracked with a unit.')
      ..addOption('note', help: 'A note to keep with this time.')
      ..addOption('kcal', help: 'For a food log: the calories.')
      ..addOption('carbs', help: 'For a food log: grams of carbohydrate.')
      ..addOption('protein', help: 'For a food log: grams of protein.')
      ..addOption('fat', help: 'For a food log: grams of fat.')
      ..addOption('min', help: 'For an exercise log: how many minutes.')
      ..addFlag('undo',
          negatable: false, help: 'Remove the latest time logged instead.');
  }

  @override
  final name = 'log';

  @override
  final aliases = const ['take'];

  @override
  final description = 'Log that you took a medication or replaced a sensor, '
      'what you ate, or the exercise you did, now or at another time.';

  @override
  String get invocation =>
      'geas log <name> [--at <when>] [--amount <n>] [--note <text>] '
      '[--undo]\n'
      '       geas log <food log> <what you ate> [--kcal <n>] [--carbs <g>]\n'
      '                           [--protein <g>] [--fat <g>] [--at <when>]\n'
      '       geas log <exercise log> [<n>min] <exercise> [<sets>...]\n'
      '                           [--min <n>] [--at <when>]\n'
      'A set is reps@weight, or sets x reps with or without a weight: '
      '5@135, 3x5@225, 3x8.';

  @override
  Future<int> run() async {
    if (rest.isEmpty) usageException('Say what to log; see `geas health`.');
    final args = argResults!;
    final session = await openSession();
    await session.pull();
    final (tracker, words) = _named(session);
    final now = context.clock();
    const measures = ['kcal', 'carbs', 'protein', 'fat'];
    final nutrition = measures.any((m) => args[m] != null);
    if (!tracker.kind.structured &&
        (words.isNotEmpty || nutrition || args['min'] != null)) {
      throw CliException('${tracker.name} isn\'t a food or exercise log, so '
          'it takes no text, nutrition or minutes. Use --note for a note.');
    }
    if (tracker.kind != TrackerKind.food && nutrition) {
      throw CliException('${tracker.name} isn\'t a food log, so it takes no '
          'nutrition.');
    }
    if (tracker.kind != TrackerKind.exercise && args['min'] != null) {
      throw CliException('${tracker.name} isn\'t an exercise log, so it '
          'takes no --min.');
    }

    if (args['undo'] as bool) {
      final latest = tracker.entries.lastOrNull;
      if (latest == null) {
        throw CliException('${tracker.name} has nothing logged.');
      }
      await session.workspace.saveTracker(tracker.withoutEntry(latest));
      out.writeln('Removed ${tracker.name} at ${formatTime(latest.at)}.');
      await session.push();
      return 0;
    }

    final atText = args['at'] as String?;
    final DateTime at;
    try {
      at = atText == null ? now : parseLogTime(atText, now: now);
    } on FormatException catch (e) {
      throw CliException('--at: ${e.message}');
    }
    if (tracker.kind == TrackerKind.food) {
      return _logFood(session, tracker, words, at);
    }
    if (tracker.kind == TrackerKind.exercise) {
      return _logExercise(session, tracker, words, at);
    }
    final amountText = args['amount'] as String?;
    final amount = amountText == null ? null : double.tryParse(amountText);
    if (amountText != null && (amount == null || amount <= 0)) {
      throw const CliException('--amount is a number, like 250.');
    }
    if (amount != null && tracker.unit == null) {
      throw CliException('${tracker.name} has no unit to measure an amount '
          'in. Add `unit: mg` to trackers/${tracker.id}.md, or edit it in '
          'the app.');
    }
    final saved = await session.workspace.saveTracker(
        tracker.log(at, amount: amount, note: args['note'] as String?));
    out.writeln('${tracker.kind.done} ${tracker.name} at ${formatTime(at)}; '
        '${trackerSummary(saved, now)}.');
    await session.push();
    return 0;
  }
}

extension on LogCommand {
  /// The tracker the first words name, and the words after it: for a food
  /// or exercise log, what was eaten or done. The longest run of words that names a tracker
  /// wins, so a tracker with spaces in its name still works.
  (Tracker, List<String>) _named(Session session) {
    for (var n = rest.length; n > 1; n--) {
      try {
        final tracker = resolveTracker(session, rest.take(n).join(' '));
        return (tracker, rest.skip(n).toList());
      } on CliException {
        // Fewer words, then.
      }
    }
    return (resolveTracker(session, rest.first), rest.skip(1).toList());
  }

  Future<int> _logFood(
    Session session,
    Tracker tracker,
    List<String> words,
    DateTime at,
  ) async {
    final args = argResults!;
    if (args['amount'] != null) {
      throw const CliException(
          'A food log takes --kcal, --carbs, --protein and --fat, not '
          '--amount.');
    }
    // Numbers can be typed as in the file (`300kcal 54c Oatmeal`) or given
    // as options, which win.
    final (typed, what) = parseFood(
        [...words, if (args['note'] case final String note) note].join(' '));
    double? number(String name, double? otherwise) {
      final text = args[name] as String?;
      if (text == null) return otherwise;
      final value = double.tryParse(text);
      if (value == null || value < 0) {
        throw CliException('--$name is a number, like 250.');
      }
      return value;
    }

    final nutrition = Nutrition(
      kcal: number('kcal', typed.kcal),
      carbs: number('carbs', typed.carbs),
      protein: number('protein', typed.protein),
      fat: number('fat', typed.fat),
    );
    if (what.isEmpty && nutrition.isEmpty) {
      throw CliException('Say what you ate: `geas log ${tracker.id} oatmeal '
          '--kcal 300`.');
    }
    final saved = await session.workspace
        .saveTracker(tracker.log(at, note: foodText(what, nutrition)));
    out.writeln('Logged ${what.isEmpty ? 'it' : what} in ${tracker.name} at '
        '${formatTime(at)}; ${trackerSummary(saved, context.clock())}.');
    await session.push();
    return 0;
  }
}

extension on LogCommand {
  Future<int> _logExercise(
    Session session,
    Tracker tracker,
    List<String> words,
    DateTime at,
  ) async {
    final args = argResults!;
    if (args['amount'] != null) {
      throw const CliException(
          'An exercise log takes minutes and sets, not --amount.');
    }
    // As in the file: `30min Walk`, `Squat 5@135 3x5@225`. A --note goes
    // after the sets.
    final typed = parseExercise(words.join(' '));
    var minutes = typed.minutes;
    if (args['min'] case final String text) {
      minutes = double.tryParse(text);
      if (minutes == null || minutes <= 0) {
        throw const CliException('--min is a number, like 30.');
      }
    }
    if (typed.name.isEmpty) {
      throw CliException('Say what you did: `geas log ${tracker.id} 30min '
          'Walk` or `geas log ${tracker.id} Squat 3x5@225`.');
    }
    final note = [
      if (typed.note != null) typed.note!,
      if (args['note'] case final String text) text,
    ].join(' ');
    if (note.isNotEmpty && typed.sets.isEmpty) {
      throw const CliException(
          'A note goes after an exercise\'s sets; without sets, put it in '
          'the name.');
    }
    final saved = await session.workspace.saveTracker(tracker.log(at,
        note: exerciseText(typed.name,
            minutes: minutes, sets: typed.sets, note: note)));
    out.writeln('Logged ${typed.name} in ${tracker.name} at '
        '${formatTime(at)}; ${trackerSummary(saved, context.clock())}.');
    await session.push();
    return 0;
  }
}

/// ` (over on calories)` for a day past a target worth staying under.
String _over(Nutrition day, Nutrition target) =>
    switch (day.overLabel(target)) {
      null => '',
      final over => ' (${over.toLowerCase()})',
    };

String _times(int n) => n == 1 ? '1 time' : '$n times';

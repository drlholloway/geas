import 'package:geas_core/geas_core.dart';
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  late Harness geas;

  setUp(() async {
    geas = await Harness.create();
    await geas.init();
  });
  tearDown(() => geas.dispose());

  Future<String> run(List<String> args) async {
    expect(await geas(args), 0, reason: '${geas.err}');
    return '${geas.out}';
  }

  Tracker remote(String id) => Tracker.parse(geas.remote('trackers/$id.md')!);

  test('add, log and list a medication', () async {
    expect(await run(['health']), contains('Nothing is tracked yet'));
    expect(await run(['health', 'add', 'Metformin']),
        contains('Tracking Metformin (metformin)'));
    expect(await run(['health']), contains('Metformin  nothing logged'));

    await run(['log', 'met', '--at', 'yesterday 8pm', '--note', 'with dinner']);
    await run(['take', 'Metformin', '--at', '8am']);
    expect(
      await run(['log', 'metformin']),
      'Taken Metformin at 2026-11-09 12:00; taken 0 min ago, 2 today, '
      '1.5 a day this week.\n',
    );
    final tracker = remote('metformin');
    expect(tracker.entries.map((e) => e.at.toLocal()), [
      DateTime(2026, 11, 8, 20),
      DateTime(2026, 11, 9, 8),
      DateTime(2026, 11, 9, 12),
    ]);
    expect(tracker.entries.first.note, 'with dinner');

    geas.now = DateTime(2026, 11, 9, 16);
    expect(await run(['health']),
        contains('Metformin  taken 4 h ago, 2 today, 1.5 a day this week'));
    final shown = await run(['health', 'show', 'met', '-n', '2']);
    expect(shown, contains('Metformin (metformin), medication\n'));
    expect(
        shown, contains('Taken 3 times since Sun 2026-11-08; last 4 h ago.'));
    expect(shown, contains('Today 2, 7 days 3 (1.5 a day)'));
    expect(shown, contains('  2026-11-09 12:00  after 4 h\n'));
    expect(shown, contains('  2026-11-09 08:00  after 12 h\n'));
    expect(shown, isNot(contains('with dinner')));
  });

  test('a sensor shows its day and how long each lasted', () async {
    await run([
      'health',
      'add',
      'CGM',
      'sensor',
      '--kind',
      'sensor',
      '--every',
      '10d'
    ]);
    await run(['log', 'cgm', '--at', '2026-10-20 09:00']);
    await run(['log', 'cgm', '--at', '2026-10-30 09:00']);
    await run(['log', 'cgm', '--at', '2026-11-05 12:00']);
    expect(remote('cgm-sensor').every, const Duration(days: 10));
    expect(
      await run(['health']),
      contains('replaced 4 days ago, day 5 of 10, lasts 8.1 days on average'),
    );
    expect(await run(['health', 'show', 'cgm']),
        contains('Next due 2026-11-15 12:00.'));
  });

  test('doses are logged and totaled in the tracker\'s unit', () async {
    await run(['health', 'add', 'Insulin', '--unit', 'u', '--dose', '12']);
    await run(['log', 'insulin', '--at', '8am']);
    expect(
      await run(['log', 'insulin', '--amount', '7.5', '--note', 'snack']),
      contains('19.5 u today, 19.5 u a day this week'),
    );
    final entries = remote('insulin').entries;
    expect(entries.map((e) => e.amount), [12, 7.5]);
    expect(entries.last.note, 'snack');
    final shown = await run(['health', 'show', 'insulin']);
    expect(shown, contains('2026-11-09 12:00  7.5 u  after 4 h  snack'));
    expect(shown, contains('2026-11-09 08:00  12 u\n'));

    await run(['health', 'add', 'Metformin']);
    expect(await geas(['log', 'met', '--amount', '500']), 1);
    expect('${geas.err}', contains('has no unit'));
    expect(await geas(['health', 'add', 'X', '--dose', '5']), 64);
    expect(await geas(['log', 'insulin', '--amount', 'lots']), 1);
  });

  test('undo removes the latest time', () async {
    await run(['health', 'add', 'Metformin']);
    await run(['log', 'met', '--at', '8am']);
    await run(['log', 'met']);
    expect(await run(['log', 'met', '--undo']),
        'Removed Metformin at 2026-11-09 12:00.\n');
    expect(remote('metformin').entries.single.at.toLocal(),
        DateTime(2026, 11, 9, 8));
  });

  test('mistakes are reported', () async {
    expect(await geas(['log', 'met']), 1);
    expect('${geas.err}', contains('Nothing is tracked yet'));
    await run(['health', 'add', 'Metformin']);
    await run(['health', 'add', 'Melatonin']);
    expect(await geas(['log', 'me']), 1);
    expect('${geas.err}', contains('More than one matches "me"'));
    expect(await geas(['log', 'met', '--at', '5pm']), 1);
    expect('${geas.err}', contains('hasn\'t happened yet'));
    expect(await geas(['health', 'add', 'metformin']), 1);
    expect(await geas(['health', 'add', 'X', '--every', 'daily']), 1);
    expect(await geas(['health', 'add', 'X', '--kind', 'pill']), 64);
  });

  test('move reorders what\'s tracked', () async {
    await run(['health', 'add', 'Metformin']);
    await run(['health', 'add', 'CGM', 'sensor', '--kind', 'sensor']);
    await run(['health', 'add', 'Vitamin D']);
    expect(await run(['health', 'move', 'vitamin', '1']),
        'Vitamin D, Metformin, CGM sensor\n');
    expect(await run(['health', 'move', 'met', '9']),
        'Vitamin D, CGM sensor, Metformin\n');
    expect(remote('metformin').order, 3);
    expect(remote('vitamin-d').order, 1);
    expect(await geas(['health', 'move', 'met', 'first']), 64);
  });

  test('rm asks before dropping a log', () async {
    await run(['health', 'add', 'Metformin']);
    await run(['log', 'met']);
    expect(await geas(['health', 'rm', 'met']), 1);
    expect(geas.remote('trackers/metformin.md'), isNotNull);
    geas.confirmAnswer = true;
    await run(['health', 'rm', 'met']);
    expect(geas.remote('trackers/metformin.md'), isNull);
  });

  test('a food log: what was eaten, its numbers, and each day\'s total',
      () async {
    expect(await run(['health', 'add', 'Food log', '--kind', 'food']),
        contains('Tracking Food log (food-log). Log what you eat with'));
    expect(
        await geas(
            ['health', 'add', 'Meals', '--kind', 'food', '--every', '4h']),
        isNot(0));

    await run([
      'log', 'food', 'log', 'Oatmeal', 'with', 'berries', //
      '--kcal', '300', '--carbs', '54', '--at', '8am',
    ]);
    // As it's written in the file, and found by the start of its name.
    expect(
      await run(['log', 'food', '350kcal', '25p', 'Salad']),
      'Logged Salad in Food log at 2026-11-09 12:00; logged 0 min ago, '
      'today 650 kcal · 54 g carbs · 25 g protein.\n',
    );
    await run(
        ['log', 'food-log', 'Pizza', '--kcal', '900', '--at', 'yesterday 7pm']);

    final log = remote('food-log');
    expect(log.kind, TrackerKind.food);
    expect(foodEntries(log).map((e) => e.what),
        ['Pizza', 'Oatmeal with berries', 'Salad']);
    expect(log.body, contains('300kcal 54c Oatmeal with berries\n'));

    expect(
        await run(['health']),
        contains('Food log  logged 0 min ago, today 650 kcal · 54 g carbs · '
            '25 g protein, a day this week 775 kcal · 27 g carbs · '
            '13 g protein'));
    final shown = await run(['health', 'show', 'food']);
    expect(shown, contains('Food log (food-log), food log\n'));
    expect(shown,
        contains('  Mon 2026-11-09  650 kcal · 54 g carbs · 25 g protein\n'));
    expect(shown, contains('    12:00  Salad  350 kcal · 25 g protein\n'));
    expect(shown,
        contains('    08:00  Oatmeal with berries  300 kcal · 54 g carbs\n'));
    expect(shown, contains('  Sun 2026-11-08  900 kcal\n'));

    await run(['log', 'food', '--undo']);
    expect(foodEntries(remote('food-log')).map((e) => e.what),
        ['Pizza', 'Oatmeal with berries']);
  });

  test('a food log needs something to log, and others take no food', () async {
    await run(['health', 'add', 'Food', '--kind', 'food']);
    await run(['health', 'add', 'Metformin']);
    expect(await geas(['log', 'food']), isNot(0));
    expect('${geas.err}', contains('Say what you ate'));
    expect(await geas(['log', 'food', 'Tea', '--kcal', 'some']), isNot(0));
    expect(await geas(['log', 'food', 'Tea', '--amount', '2']), isNot(0));
    expect(await geas(['log', 'metformin', 'Tea']), isNot(0));
    expect('${geas.err}', contains('isn\'t a food or exercise log'));
    expect(await geas(['log', 'metformin', '--kcal', '5']), isNot(0));
  });

  test('an exercise log: activities, sets, and each day\'s total', () async {
    expect(
        await run(
            ['health', 'add', 'Gym', '--kind', 'exercise', '--every', '2d']),
        contains('Tracking Gym (gym). Log with `geas log gym 30min Walk`'));
    expect(remote('gym').unit, 'lb');
    expect(
        await geas(
            ['health', 'add', 'Runs', '--kind', 'exercise', '--unit', 'stone']),
        isNot(0));

    await run(['log', 'gym', 'Squat', '3x5@185', '--at', 'yesterday 6pm']);
    await run(['log', 'gym', '30min', 'Walk', '--at', '8am']);
    await run(['log', 'gym', 'Row', '--min', '10', '--at', '9am']);
    expect(
      await run(
          ['log', 'gym', 'squat', '5@135', '3x5@205', '--note', 'felt strong']),
      'Logged squat in Gym at 2026-11-09 12:00; logged 0 min ago, '
      'today 40 min · 4 sets · 3750 lb lifted, '
      'this week 2 days · 40 min · 7 sets · 6525 lb lifted.\n',
    );

    final log = remote('gym');
    expect(log.kind, TrackerKind.exercise);
    expect(log.body, contains(' 30min Walk\n'));
    expect(log.body, contains(' 10min Row\n'));
    expect(log.body, contains(' squat 5@135 3x5@205 felt strong\n'));

    final shown = await run(['health', 'show', 'gym']);
    expect(shown, contains('Gym (gym), exercise log, every 2 days\n'));
    expect(shown, contains('  Next due 2026-11-11 12:00.\n'));
    expect(shown,
        contains('  Mon 2026-11-09  40 min · 4 sets · 3750 lb lifted\n'));
    expect(
        shown,
        contains('    12:00  squat  5 @ 135 lb · 3×5 @ 205 lb  new best  '
            'felt strong\n'));
    expect(shown, contains('    08:00  Walk  30 min\n'));
    expect(shown, contains('  Sun 2026-11-08  3 sets · 2775 lb lifted\n'));
    expect(shown, contains('    18:00  Squat  3×5 @ 185 lb\n'));
  });

  test('an exercise log needs a name, and takes no nutrition', () async {
    await run(['health', 'add', 'Gym', '--kind', 'exercise', '--unit', 'kg']);
    await run(['health', 'add', 'Food', '--kind', 'food']);
    expect(remote('gym').unit, 'kg');
    expect(await geas(['log', 'gym']), isNot(0));
    expect('${geas.err}', contains('Say what you did'));
    expect(await geas(['log', 'gym', '3x5@100']), isNot(0));
    expect(await geas(['log', 'gym', 'Walk', '--min', 'long']), isNot(0));
    expect(await geas(['log', 'gym', 'Walk', '--kcal', '100']), isNot(0));
    expect(await geas(['log', 'gym', 'Walk', '--note', 'sunny']), isNot(0));
    expect(await geas(['log', 'food', 'Tea', '--min', '5']), isNot(0));
    expect('${geas.err}', contains('isn\'t an exercise log'));
  });

  test('a food log\'s daily targets, and days against them', () async {
    await run(['health', 'add', 'Food', '--kind', 'food']);
    await run(['health', 'add', 'Metformin']);
    expect(await run(['health', 'target', 'food']),
        contains('Food has no daily targets.'));
    expect(
      await run(
          ['health', 'target', 'food', '--kcal', '2000', '--protein', '120']),
      'Food daily targets: 2000 kcal · 120 g protein.\n',
    );
    expect(remote('food').target, '2000kcal 120p');
    // One at a time; the others stay.
    expect(await run(['health', 'target', 'food', '--carbs', '250']),
        'Food daily targets: 2000 kcal · 250 g carbs · 120 g protein.\n');

    expect(
      await run(['log', 'food', 'Oatmeal', '--kcal', '300', '--carbs', '54']),
      contains('today 300 of 2000 kcal · 54 of 250 g carbs · '
          '0 of 120 g protein'),
    );
    final shown = await run(['health', 'show', 'food']);
    expect(
        shown,
        contains(
            '  Daily targets: 2000 kcal · 250 g carbs · 120 g protein.\n'));
    expect(
        shown,
        contains('  Mon 2026-11-09  300 of 2000 kcal · 54 of 250 g carbs · '
            '0 of 120 g protein\n'));

    // Past calories, carbs or fat is called out; protein isn't.
    await run(['health', 'target', 'food', '--carbs', '50', '--protein', '10']);
    expect(
      await run(['log', 'food', 'Eggs', '--protein', '30']),
      contains('today 300 of 2000 kcal · 54 of 50 g carbs · '
          '30 of 10 g protein (over on carbs).'),
    );
    expect(await run(['health', 'show', 'food']),
        contains('30 of 10 g protein (over on carbs)\n'));

    // 0 takes one away.
    await run([
      'health',
      'target',
      'food',
      '--kcal',
      '0',
      '--carbs',
      '0',
      '--protein',
      '0'
    ]);
    expect(remote('food').target, isNull);
    expect(await geas(['health', 'target', 'food', '--fat', 'low']), isNot(0));
    expect(
        await geas(['health', 'target', 'metformin', '--kcal', '5']), isNot(0));
    expect('${geas.err}', contains('isn\'t a food log'));
  });
}

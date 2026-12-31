import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/features/health/food_log.dart';
import 'package:geas/features/shell/sidebar.dart';
import 'package:geas/state/home_widget.dart';
import 'package:geas/state/sync.dart';
import 'package:geas_core/geas_core.dart';

import 'harness.dart';

void main() {
  late TestApp app;

  setUp(() async {
    app = TestApp();
    await app.seed();
  });

  Finder inSidebar(String text) =>
      find.descendant(of: find.byType(Sidebar), matching: find.text(text));

  Tracker? remote(String id) {
    final bytes = app.github.files[trackerPath(id)];
    return bytes == null ? null : Tracker.parse(utf8.decode(bytes));
  }

  Future<void> openHealth(WidgetTester tester) async {
    await app.pump(tester);
    await tester.tap(inSidebar('Health'));
    await tester.pumpAndSettle();
  }

  /// A tracker's name on its card, which a tab may share.
  Finder card(String name) =>
      find.descendant(of: find.byType(Card), matching: find.text(name));

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(Tab, label));
    await tester.pumpAndSettle();
  }

  Future<void> sync(WidgetTester tester) async {
    await tester.pump(syncDelay);
    await tester.pumpAndSettle();
  }

  testWidgets('the Health view shows when and how often', (tester) async {
    await openHealth(tester);
    expect(find.text('Taken 3 h 55 min ago  ·  Today 08:05'), findsOneWidget);
    expect(
      find.text('1 today  ·  1.6 a day this week  ·  1.7 a day over 30 days'),
      findsOneWidget,
    );
    expect(find.text('Replaced 4.1 days ago  ·  Nov 4 09:05'), findsOneWidget);
    expect(
      find.text('Day 5 of 10  ·  lasts 9.7 days on average'),
      findsOneWidget,
    );
    expect(find.text('Next due Sat 09:05'), findsOneWidget);
    // A bar a day; the tooltips carry the counts.
    expect(find.byTooltip('Today: 1'), findsOneWidget);
    expect(find.byTooltip('Yesterday: 2'), findsOneWidget);
  });

  testWidgets('Take logs now, syncs, and can be undone', (tester) async {
    await openHealth(tester);
    final before = remote('metformin')!.entries.length;
    await tester.tap(find.widgetWithText(FilledButton, 'Take'));
    await tester.pump();
    expect(find.text('Taken 0 min ago  ·  Today 12:00'), findsOneWidget);
    expect(find.textContaining('2 today'), findsOneWidget);
    expect(find.text('Taken Metformin at Today 12:00'), findsOneWidget);
    await sync(tester);
    expect(remote('metformin')!.entries.length, before + 1);
    expect(remote('metformin')!.entries.last.at.toLocal(), now);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 today'), findsOneWidget);
    await sync(tester);
    expect(remote('metformin')!.entries.length, before);
  });

  testWidgets('tracking something new', (tester) async {
    await openHealth(tester);
    await tester.tap(find.byTooltip('Track something'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'metformin');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('"metformin" is already tracked.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Name'),
      'Infusion set',
    );
    await tester.tap(find.text('Sensor'));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'Replace every'),
      'often',
    );
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('Like 12h, 10d or 2w'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Replace every'),
      '3d',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Infusion set'), findsOneWidget);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Replace').last);
    await sync(tester);
    final tracker = remote('infusion-set')!;
    expect(tracker.kind, TrackerKind.sensor);
    expect(tracker.every, const Duration(days: 3));
    expect(tracker.entries.single.at.toLocal(), now);
  });

  testWidgets('a tracker\'s history, removing a time, and editing', (
    tester,
  ) async {
    await openHealth(tester);
    await tester.tap(find.text('CGM sensor'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sensor  ·  every 10 days  ·  4 logged since Oct 6'),
      findsOneWidget,
    );
    expect(find.text('Last 90 days'), findsOneWidget);
    expect(find.text('Nov 4 09:05'), findsOneWidget);
    expect(find.text('10 days after the last'), findsNWidgets(2));
    expect(find.text('9 days after the last'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove Nov 4 09:05'));
    await tester.pumpAndSettle();
    expect(find.text('Nov 4 09:05'), findsNothing);
    expect(find.textContaining('Due since Nov 4'), findsOneWidget);
    // Overdue trackers are counted in the sidebar.
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Health'),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Dexcom');
    await tester.enterText(find.widgetWithText(TextField, 'Replace every'), '');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Dexcom'), findsOneWidget);
    await sync(tester);
    final tracker = remote('cgm-sensor')!;
    expect(tracker.name, 'Dexcom');
    expect(tracker.every, isNull);
    expect(tracker.entries, hasLength(3));
  });

  testWidgets('dragging a card by its handle reorders the list', (
    tester,
  ) async {
    await openHealth(tester);
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Metformin'), lessThan(top('CGM sensor')));

    final drag = await tester.startGesture(
      tester.getCenter(find.byTooltip('Drag to reorder').first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 11; i++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(top('CGM sensor'), lessThan(top('Metformin')));
    // The cards still open and log.
    expect(find.widgetWithText(FilledButton, 'Take'), findsOneWidget);
    await sync(tester);
    expect(remote('cgm-sensor')!.order, 1);
    expect(remote('metformin')!.order, 2);
    expect(remote('metformin')!.entries, isNotEmpty);
  });

  testWidgets('a medication with a unit totals its doses', (tester) async {
    await openHealth(tester);
    await tester.tap(find.byTooltip('Track something'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Insulin');
    await tester.enterText(find.widgetWithText(TextField, 'Usual dose'), '12');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('Give the unit too, like mg'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Unit'), 'u');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Take').last);
    await tester.pump();
    expect(find.text('12 u today  ·  12 u a day this week'), findsOneWidget);
    expect(find.byTooltip('Today: 12 u'), findsOneWidget);

    await tester.tap(find.text('Insulin'));
    await tester.pumpAndSettle();
    expect(find.textContaining('12 u each'), findsOneWidget);
    await tester.tap(find.text('A different amount'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '7.5');
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('19.5 u today'), findsOneWidget);
    expect(find.textContaining('7.5 u'), findsWidgets);

    await sync(tester);
    final tracker = remote('insulin')!;
    expect((tracker.unit, tracker.dose), ('u', 12));
    expect(tracker.entries.map((e) => e.amount), [12, 7.5]);

    // Undo finds the entry by its amount too.
    await tester.tap(find.text('Take now'));
    await tester.pump();
    expect(find.textContaining('31.5 u today'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('19.5 u today'), findsOneWidget);
  });

  testWidgets('stop tracking deletes the log everywhere', (tester) async {
    await openHealth(tester);
    await tester.tap(find.text('Metformin'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop tracking'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is deleted on every device'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Stop tracking'));
    await tester.pumpAndSettle();
    expect(find.text('Metformin'), findsNothing);
    expect(find.text('CGM sensor'), findsOneWidget);
    await sync(tester);
    expect(remote('metformin'), isNull);
  });

  testWidgets('with nothing tracked, a button adds the first', (tester) async {
    app.github.commit({
      trackerPath('metformin'): null,
      trackerPath('cgm-sensor'): null,
    });
    await openHealth(tester);
    expect(
      find.textContaining('No medications or sensors yet.'),
      findsOneWidget,
    );
    // The tab's own button, in place of the floating one.
    expect(find.byTooltip('Track something'), findsNothing);
    await tester.tap(find.text('Track something'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Vitamin D');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Vitamin D'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Take'), findsOneWidget);
  });

  testWidgets('the phone layout fits', (tester) async {
    await app.pump(tester, size: const Size(400, 860));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(inSidebar('Health'));
    await tester.pumpAndSettle();
    expect(find.text('Metformin'), findsOneWidget);
    await tester.tap(find.text('Metformin'));
    await tester.pumpAndSettle();
    expect(find.text('Take now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('tabs', () {
    Future<void> pushLogs() async {
      for (final t in [
        Tracker(id: 'food', name: 'Meals', kind: TrackerKind.food, order: 3),
        Tracker(id: 'gym', name: 'Gym', kind: TrackerKind.exercise, order: 4),
      ]) {
        app.github.commit({trackerPath(t.id): utf8.encode(t.encode())});
      }
    }

    testWidgets('meds and sensors, food and exercise each have their own', (
      tester,
    ) async {
      await pushLogs();
      await openHealth(tester);
      expect(card('Metformin'), findsOneWidget);
      expect(card('CGM sensor'), findsOneWidget);
      expect(card('Meals'), findsNothing);
      expect(card('Gym'), findsNothing);

      await openTab(tester, 'Food');
      expect(card('Meals'), findsOneWidget);
      expect(card('Metformin'), findsNothing);
      expect(card('Gym'), findsNothing);

      await openTab(tester, 'Exercise');
      expect(card('Gym'), findsOneWidget);
      expect(card('Meals'), findsNothing);
    });

    testWidgets('coming back from a log returns to its tab', (tester) async {
      await pushLogs();
      await openHealth(tester);
      await openTab(tester, 'Food');
      await tester.tap(card('Meals'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(card('Meals'), findsOneWidget);
      expect(card('Metformin'), findsNothing);
    });

    testWidgets('Health opens on the first tab with something in it', (
      tester,
    ) async {
      await pushLogs();
      app.github.commit({
        trackerPath('metformin'): null,
        trackerPath('cgm-sensor'): null,
      });
      await openHealth(tester);
      expect(card('Meals'), findsOneWidget);
    });

    testWidgets('an empty tab adds its own kind, and the new one shows', (
      tester,
    ) async {
      await openHealth(tester);
      await openTab(tester, 'Exercise');
      expect(find.textContaining('No exercise log yet.'), findsOneWidget);
      await tester.tap(find.text('Add an exercise log'));
      await tester.pumpAndSettle();
      // Already an exercise log: nothing to take, weights to choose.
      expect(find.widgetWithText(TextField, 'Usual dose'), findsNothing);
      expect(find.widgetWithText(TextField, 'Exercise every'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Gym');
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(card('Gym'), findsOneWidget);
      await sync(tester);
      expect(remote('gym')!.kind, TrackerKind.exercise);
    });

    testWidgets('reordering one tab leaves the others where they were', (
      tester,
    ) async {
      // A food log between the two on the first tab.
      final food = Tracker(
        id: 'food',
        name: 'Meals',
        kind: TrackerKind.food,
        order: 2,
      );
      final sensor = remote('cgm-sensor')!.copyWith(order: 3);
      app.github.commit({
        trackerPath('food'): utf8.encode(food.encode()),
        trackerPath('cgm-sensor'): utf8.encode(sensor.encode()),
      });
      await openHealth(tester);
      final drag = await tester.startGesture(
        tester.getCenter(find.byTooltip('Drag to reorder').first),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 11; i++) {
        await drag.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      await sync(tester);
      expect(remote('cgm-sensor')!.order, 1);
      expect(remote('food')!.order, 2);
      expect(remote('metformin')!.order, 3);
    });
  });

  group('a food log', () {
    Future<void> addFoodLog(WidgetTester tester) async {
      await openHealth(tester);
      await tester.tap(find.byTooltip('Track something'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Food');
      await tester.tap(find.text('Food log'));
      await tester.pump();
      // Nothing is due or dosed in a food log.
      expect(find.widgetWithText(TextField, 'Take every'), findsNothing);
      expect(find.widgetWithText(TextField, 'Usual dose'), findsNothing);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }

    Future<void> fill(
      WidgetTester tester, {
      String? what,
      String? kcal,
      String? carbs,
      String? protein,
      String? fat,
    }) async {
      for (final (label, text) in [
        ('What', what),
        ('Calories', kcal),
        ('Carbs', carbs),
        ('Protein', protein),
        ('Fat', fat),
      ]) {
        if (text == null) continue;
        await tester.enterText(find.widgetWithText(TextField, label), text);
      }
      await tester.pump();
    }

    testWidgets('logging what was eaten, with its numbers', (tester) async {
      await addFoodLog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();
      expect(find.text('Log food'), findsOneWidget);

      // Nothing to log yet, then a number that isn't one.
      await tester.tap(find.widgetWithText(FilledButton, 'Log').last);
      await tester.pump();
      expect(find.text('Say what you ate, or give a number.'), findsOneWidget);
      await fill(tester, what: 'Oatmeal', kcal: 'lots');
      await tester.tap(find.widgetWithText(FilledButton, 'Log').last);
      await tester.pump();
      expect(
        find.text('The numbers are plain numbers, like 250.'),
        findsOneWidget,
      );

      await fill(tester, kcal: '300', carbs: '54', protein: '10', fat: '5');
      await tester.tap(find.widgetWithText(FilledButton, 'Log').last);
      await tester.pumpAndSettle();
      expect(find.text('Logged 0 min ago  ·  Today 12:00'), findsOneWidget);
      expect(
        find.text('Today: 300 kcal · 54 g carbs · 10 g protein · 5 g fat'),
        findsOneWidget,
      );
      expect(find.byTooltip('Today: 300 kcal'), findsOneWidget);
      await sync(tester);
      final log = remote('food')!;
      expect(log.kind, TrackerKind.food);
      expect(log.body, endsWith(' 300kcal 54c 10p 5f Oatmeal\n'));
      expect(log.entries.single.at.toLocal(), now);
    });

    testWidgets('a name that would read as a number is refused', (
      tester,
    ) async {
      await addFoodLog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();
      await fill(tester, what: '2c of rice');
      await tester.tap(find.widgetWithText(FilledButton, 'Log').last);
      await tester.pump();
      expect(
        find.text('Start with a word: "2c" reads as a number.'),
        findsOneWidget,
      );
    });

    testWidgets('its screen: days with totals, what was eaten before, '
        'editing and removing', (tester) async {
      await addFoodLog(tester);
      await tester.tap(card('Food'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing logged yet'), findsOneWidget);

      await tester.tap(find.text('Log food'));
      await tester.pumpAndSettle();
      await fill(tester, what: 'Oatmeal', kcal: '300', carbs: '54');
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();

      // Typing it again offers it, with the numbers it had.
      await tester.tap(find.text('Log food'));
      await tester.pumpAndSettle();
      await fill(tester, what: 'oat');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oatmeal').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Calories'))
            .controller!
            .text,
        '300',
      );
      await fill(tester, kcal: '150', carbs: '');
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();

      expect(find.text('Food log  ·  2 logged since Today'), findsOneWidget);
      expect(find.text('Today'), findsWidgets);
      expect(find.text('450 kcal · 54 g carbs'), findsOneWidget);
      expect(find.text('12:00  ·  300 kcal · 54 g carbs'), findsOneWidget);
      expect(find.text('12:00  ·  150 kcal'), findsOneWidget);

      // Tap one to change it; its time stays.
      await tester.tap(find.text('12:00  ·  150 kcal'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Today 12:00'), findsOneWidget);
      await fill(tester, what: 'Granola', protein: '8');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Granola'), findsOneWidget);
      expect(find.text('12:00  ·  150 kcal · 8 g protein'), findsOneWidget);
      expect(find.text('450 kcal · 54 g carbs · 8 g protein'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove Oatmeal'));
      await tester.pumpAndSettle();
      expect(find.text('Oatmeal'), findsNothing);
      await sync(tester);
      final entry = foodEntries(remote('food')!).single;
      expect(entry.what, 'Granola');
      expect(entry.nutrition, const Nutrition(kcal: 150, protein: 8));
    });

    testWidgets('daily targets, and today against them', (tester) async {
      await addFoodLog(tester);
      await tester.tap(card('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log food'));
      await tester.pumpAndSettle();
      await fill(tester, what: 'Oatmeal', kcal: '300', carbs: '54');
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();
      expect(find.byType(TargetBars), findsNothing);

      await tester.tap(find.byTooltip('Options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Daily targets, each optional'), findsOneWidget);
      await fill(tester, kcal: 'many');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Targets are numbers, like 2000.'), findsOneWidget);
      await fill(tester, kcal: '2000', carbs: '40', protein: '120');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Today: 300 of 2000 kcal · 54 of 40 g carbs · 0 of 120 g protein',
        ),
        findsOneWidget,
      );
      expect(find.text('300 of 2000 kcal  ·  1700 left'), findsOneWidget);
      expect(find.text('54 of 40 g  ·  14 over'), findsOneWidget);
      expect(find.text('0 of 120 g  ·  120 left'), findsOneWidget);
      // Over on carbs is flagged, here and on the card; the bar turns too.
      final flagged = tester.widget<Text>(find.text('54 of 40 g  ·  14 over'));
      expect(flagged.style!.fontWeight, FontWeight.w600);
      expect(
        tester
            .widget<Text>(find.text('300 of 2000 kcal  ·  1700 left'))
            .style!
            .fontWeight,
        isNot(FontWeight.w600),
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Over on carbs today'), findsOneWidget);
      await tester.tap(card('Food'));
      await tester.pumpAndSettle();
      // The day's heading reads against them too, and is flagged.
      expect(
        tester.widget<Text>(find.text('Over on carbs')).style!.fontWeight,
        FontWeight.w600,
      );
      expect(
        find.text('300 of 2000 kcal · 54 of 40 g carbs · 0 of 120 g protein'),
        findsOneWidget,
      );
      await sync(tester);
      expect(remote('food')!.target, '2000kcal 40c 120p');

      // Emptying every target takes them away.
      await tester.tap(find.byTooltip('Options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Protein'))
            .controller!
            .text,
        '120',
      );
      await fill(tester, kcal: '', carbs: '', protein: '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(TargetBars), findsNothing);
      expect(find.text('Today: 300 kcal · 54 g carbs'), findsOneWidget);
      await sync(tester);
      expect(remote('food')!.target, isNull);
    });

    testWidgets('it stays off the Health widget, which only taps', (
      tester,
    ) async {
      expect(
        healthSnapshot([
          Tracker(id: 'food', name: 'Food', kind: TrackerKind.food),
          Tracker(id: 'met', name: 'Metformin'),
        ], now: now)['trackers'],
        hasLength(1),
      );
    });
  });

  group('an exercise log', () {
    Future<void> addExerciseLog(WidgetTester tester) async {
      await openHealth(tester);
      await tester.tap(find.byTooltip('Track something'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Gym');
      await tester.tap(find.text('Exercise log'));
      await tester.pump();
      expect(find.widgetWithText(TextField, 'Usual dose'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Exercise every'),
        '2d',
      );
      await tester.tap(find.text('kg'));
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }

    Future<void> enter(
      WidgetTester tester,
      String label,
      String text, [
      int at = 0,
    ]) async {
      await tester.enterText(
        find.widgetWithText(TextField, label).at(at),
        text,
      );
      await tester.pump();
    }

    Future<void> save(WidgetTester tester, [String button = 'Log']) async {
      await tester.tap(find.widgetWithText(FilledButton, button).last);
      await tester.pumpAndSettle();
    }

    testWidgets('an activity and its minutes, from the Health view', (
      tester,
    ) async {
      await addExerciseLog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Log'));
      await tester.pumpAndSettle();
      expect(find.text('Log exercise'), findsOneWidget);

      await save(tester);
      expect(find.text('Say what you did.'), findsOneWidget);
      await enter(tester, 'Exercise', 'Walk');
      await enter(tester, 'Minutes', 'a while');
      await save(tester);
      expect(find.text('Minutes is a number, like 30.'), findsOneWidget);
      await enter(tester, 'Minutes', '30');
      await save(tester);

      expect(find.text('Today: 30 min'), findsOneWidget);
      expect(find.text('This week: 1 day · 30 min'), findsOneWidget);
      expect(find.text('Next due Tue 12:00'), findsOneWidget);
      expect(find.byTooltip('Today: 30 min'), findsOneWidget);
      await sync(tester);
      final log = remote('gym')!;
      expect(log.kind, TrackerKind.exercise);
      expect(log.unit, 'kg');
      expect(log.every, const Duration(days: 2));
      expect(log.body, endsWith(' 30min Walk\n'));
    });

    testWidgets('sets with reps and weight, last time\'s offered again, '
        'and a new best', (tester) async {
      await addExerciseLog(tester);
      await tester.tap(find.text('Gym'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log exercise'));
      await tester.pumpAndSettle();

      await enter(tester, 'Exercise', 'Squat');
      await tester.tap(find.text('Add a set'));
      await tester.pump();
      await enter(tester, 'Weight', '60');
      await save(tester);
      expect(find.text('Set 1 needs its reps, like 8.'), findsOneWidget);
      await enter(tester, 'Reps', '5');
      // A second set starts as a copy of the first.
      await tester.tap(find.text('Add a set'));
      await tester.pump();
      await tester.tap(find.text('Add a set'));
      await tester.pump();
      await enter(tester, 'Weight', '100', 2);
      await tester.tap(find.byTooltip('Remove set 2'));
      await tester.pump();
      await save(tester);

      expect(find.text('Squat'), findsOneWidget);
      expect(find.text('12:00  ·  5 @ 60 kg · 5 @ 100 kg'), findsOneWidget);
      expect(find.text('2 sets · 800 kg lifted'), findsOneWidget);
      expect(find.text('Today: 2 sets · 800 kg lifted'), findsOneWidget);
      // With no minutes logged, the bars count exercises.
      expect(find.byTooltip('Today: 1'), findsOneWidget);

      // Typing it again starts from the sets it had.
      await tester.tap(find.text('Log exercise'));
      await tester.pumpAndSettle();
      await enter(tester, 'Exercise', 'squ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Squat').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Reps'), findsNWidgets(2));
      await enter(tester, 'Weight', '110', 1);
      await save(tester);
      expect(
        find.text('12:00  ·  5 @ 60 kg · 5 @ 110 kg  ·  new best'),
        findsOneWidget,
      );

      // Tap one to change it.
      await tester.tap(find.text('12:00  ·  5 @ 60 kg · 5 @ 100 kg'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      await enter(tester, 'Exercise', '3x5');
      await save(tester, 'Save');
      expect(
        find.text('"3x5" would read as sets or minutes. Name it in words.'),
        findsOneWidget,
      );
      await enter(tester, 'Exercise', 'Front squat');
      await enter(tester, 'Reps', '8', 1);
      await save(tester, 'Save');
      expect(find.text('Front squat'), findsOneWidget);
      expect(find.text('12:00  ·  5 @ 60 kg · 8 @ 100 kg'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove Squat'));
      await tester.pumpAndSettle();
      await sync(tester);
      final entry = exerciseEntries(remote('gym')!).single;
      expect(entry.name, 'Front squat');
      expect(entry.sets, const [ExerciseSet(5, 60), ExerciseSet(8, 100)]);
    });
  });
}

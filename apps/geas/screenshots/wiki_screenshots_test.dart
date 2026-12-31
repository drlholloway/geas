// Screenshots for the wiki, drawn by the real app against the fake GitHub
// and the sample tasks, so no one's own data ends up in them.
//
//   just screenshots              writes build/screenshots/*.png
//   GEAS_SHOTS=<dir> just screenshots
//
// Not part of `just test`: these only write pictures.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/features/shell/sidebar.dart';
import 'package:geas/main.dart';
import 'package:geas/state/environment.dart';
import 'package:geas/state/store.dart';
import 'package:geas_core/geas_core.dart';

import '../test/harness.dart';

const octocat = RepoRef('octocat', 'geas-data');
const desktop = Size(1200, 820);
const phone = Size(400, 860);
const _frame = Key('frame');

final outDir = Platform.environment['GEAS_SHOTS'] ?? 'build/screenshots';
final today = LocalDate.of(now);

void main() {
  setUpAll(_loadFonts);

  late TestApp app;
  setUp(
    () => app = TestApp(
      dataRepo: octocat,
      hostname: 'MacBook-Air',
      version: _pubspecVersion(),
    ),
  );

  Finder inSidebar(String text) =>
      find.descendant(of: find.byType(Sidebar), matching: find.text(text));

  Future<void> go(WidgetTester tester, String view) async {
    await tester.tap(inSidebar(view));
    await tester.pumpAndSettle();
  }

  /// Closes the task sheet by tapping the dimmed list above it.
  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(700, 40));
    await tester.pumpAndSettle();
  }

  shotTest('setup', (tester) async {
    await pump(tester, app, size: const Size(1000, 1100));
    await tester.enterText(
      find.widgetWithText(TextField, 'GitHub account'),
      'octocat',
    );
    await shot(tester, 'setup');
  });

  shotTest('tasks', (tester) async {
    await app.seed();
    pushOrders(app);
    await pump(tester, app);
    await shot(tester, 'inbox');

    await go(tester, 'Today');
    await shot(tester, 'today');

    await go(tester, 'Pedals');
    await tester.tap(find.byTooltip('List options'));
    await tester.pumpAndSettle();
    await shot(tester, 'list-menu');
    await tester.tapAt(const Offset(700, 400));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Garden');
    await shot(tester, 'new-list');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await go(tester, 'Pedals');
    await tester.tap(find.text('Order 1N914s'));
    await tester.pumpAndSettle();
    await shot(tester, 'task-sheet');
    await closeSheet(tester);
  });

  shotTest('matrix', (tester) async {
    await app.seed();
    await pump(tester, app);
    await go(tester, 'Matrix');
    await tester.tap(find.byTooltip('All four on one screen'));
    await tester.pumpAndSettle();
    await shot(tester, 'matrix-grid');
    await tester.tap(find.byTooltip('One quadrant at a time'));
    await tester.pumpAndSettle();
    await shot(tester, 'matrix-columns');
  });

  shotTest('orders', (tester) async {
    await app.seed();
    pushOrders(app);
    await pump(tester, app);
    await go(tester, 'Orders');
    await shot(tester, 'orders');

    await tester.tap(find.byTooltip('Add an order'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, "What's coming"),
      'Footswitches',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Vendor'), 'Tayda');
    await tester.enterText(
      find.widgetWithText(TextField, 'Order number'),
      'TE-2207815',
    );
    await tester.pump();
    await shot(tester, 'new-order');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fuzz enclosures'));
    await tester.pumpAndSettle();
    await shot(tester, 'order-sheet');
  });

  shotTest('health', (tester) async {
    await app.seed();
    await pump(tester, app);
    await go(tester, 'Health');
    await shot(tester, 'health');
    await tester.tap(find.text('Metformin'));
    await tester.pumpAndSettle();
    await shot(tester, 'health-tracker');
  });

  shotTest('food and exercise logs', (tester) async {
    await app.seed();
    final (food, gym) = _logs();
    app.github.commit({
      trackerPath(food.id): utf8.encode(food.encode()),
      trackerPath(gym.id): utf8.encode(gym.encode()),
    }, message: 'logs');
    await pump(tester, app);
    await go(tester, 'Health');
    await tester.tap(find.widgetWithText(Tab, 'Food'));
    await tester.pumpAndSettle();
    await shot(tester, 'health-logs');
    await tester.tap(
      find.descendant(of: find.byType(Card), matching: find.text('Food')),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'health-food');
    await tester.tap(find.text('Log food'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'What'), 'Oat');
    await shot(tester, 'health-food-log');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.pumpAndSettle();
    await shot(tester, 'health-exercise');
    await tester.tap(find.text('Log exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Exercise'), 'Squ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Squat').last);
    await shot(tester, 'health-exercise-log');
  });

  shotTest('food and exercise logs on a phone', (tester) async {
    await app.seed();
    final (food, gym) = _logs();
    app.github.commit({
      trackerPath(food.id): utf8.encode(food.encode()),
      trackerPath(gym.id): utf8.encode(gym.encode()),
    }, message: 'logs');
    await pump(tester, app, size: phone);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await go(tester, 'Health');
    await tester.tap(find.widgetWithText(Tab, 'Exercise'));
    await tester.pumpAndSettle();
    await shot(tester, 'phone-health-logs');
    await tester.tap(find.text('Gym'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Exercise'), 'Squ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Squat').last);
    await shot(tester, 'phone-exercise-log');
  });

  shotTest('health on a phone', (tester) async {
    await app.seed();
    await pump(tester, app, size: phone);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await go(tester, 'Health');
    await shot(tester, 'phone-health');
  });

  shotTest('search', (tester) async {
    await app.seed();
    await pump(tester, app);
    await go(tester, 'Search');
    await tester.enterText(
      find.widgetWithText(TextField, 'Search tasks'),
      '#errands',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save as a filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Errands');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await go(tester, 'Search');
    await tester.enterText(
      find.widgetWithText(TextField, 'Search tasks'),
      'order ^pedals is:all',
    );
    await tester.pumpAndSettle();
    await shot(tester, 'search');
    await go(tester, 'Errands');
    await shot(tester, 'filter');
  });

  shotTest('repeat', (tester) async {
    await app.seed();
    await pump(tester, app);
    await tester.tap(find.text('Reply to the luthier'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repeat'));
    await tester.pumpAndSettle();
    await shot(tester, 'repeat-menu');
  });

  shotTest('folders', (tester) async {
    await app.seed();
    app.github.commit({
      folderPath('workbench'): utf8.encode(
        const Folder(id: 'workbench', name: 'Workbench', order: 1).encode(),
      ),
      folderPath('diabetes'): utf8.encode(
        const Folder(id: 'diabetes', name: 'Diabetes', order: 2).encode(),
      ),
      'lists/pedals.yaml': utf8.encode(
        const TaskList(
          id: 'pedals',
          name: 'Pedals',
          color: '#E07A2F',
          order: 1,
          folder: 'workbench',
        ).encode(),
      ),
      filterPath('tayda'): utf8.encode(
        const SavedFilter(
          id: 'tayda',
          name: 'Tayda orders',
          query: '#tayda',
          order: 1,
          folder: 'workbench',
        ).encode(),
      ),
    });
    for (final id in ['metformin', 'cgm-sensor']) {
      final tracker = Tracker.parse(
        utf8.decode(app.github.files[trackerPath(id)]!),
      );
      app.github.commit({
        trackerPath(id): utf8.encode(
          tracker.copyWith(folder: 'diabetes').encode(),
        ),
      });
    }
    await pump(tester, app);
    await go(tester, 'Pedals');
    await tester.tap(find.byTooltip('List options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to folder'));
    await tester.pumpAndSettle();
    await shot(tester, 'move-to-folder');
    await tester.tapAt(const Offset(700, 760));
    await tester.pumpAndSettle();
    await go(tester, 'Health');
    await shot(tester, 'folders');
  });

  shotTest('conflicts', (tester) async {
    await app.seed();
    await pump(tester, app);
    // This device and another both retitle a task; this one is newer.
    final MapEntry(key: path, value: task) = [
      for (final MapEntry(:key, :value) in app.github.files.entries)
        if (key.endsWith('.md') && !isTrackerPath(key))
          MapEntry(key, Task.parse(utf8.decode(value))),
    ].singleWhere((e) => e.value.title == 'Reply to the luthier');
    ProviderScope.containerOf(tester.element(find.byType(GeasApp)))
        .read(taskStoreProvider.notifier)
        .edit(task.id, (t) => t.copyWith(title: 'Reply to the luthier today'));
    app.github.commit({
      path: utf8.encode(
        task
            .copyWith(
              title: 'Write to the luthier',
              updated: now.subtract(const Duration(hours: 1)),
            )
            .encode(),
      ),
    });
    await tester.tap(find.byTooltip('Sync now'));
    await tester.pumpAndSettle();
    await shot(tester, 'sync-conflict');

    await tester.tap(find.textContaining('Sync kept one side'));
    await tester.pumpAndSettle();
    await shot(tester, 'conflicts');
  });

  shotTest('settings', (tester) async {
    await app.seed(tokenExpires: now.add(const Duration(days: 9)));
    await pump(tester, app);
    await shot(tester, 'token-warning');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await shot(tester, 'settings');
    await tester.scrollUntilVisible(
      find.text('Source code'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await shot(tester, 'about');
  });

  shotTest('phone', (tester) async {
    await app.seed();
    pushOrders(app);
    await pump(tester, app, size: phone);
    await shot(tester, 'phone-inbox');
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await shot(tester, 'phone-drawer');
    await go(tester, 'Matrix');
    await tester.tap(find.byTooltip('All four on one screen'));
    await tester.pumpAndSettle();
    await shot(tester, 'phone-matrix');
  });
}

/// The app's version from pubspec.yaml, without the build number.
String _pubspecVersion() {
  final line = File('pubspec.yaml')
      .readAsLinesSync()
      .firstWhere((l) => l.startsWith('version:'));
  return line.split(':').last.trim().split('+').first;
}

/// Orders in the fake repo: one on its way, arriving today; one ordered;
/// one delivered.
void pushOrders(TestApp app) {
  void push(Task task) =>
      app.github.commit({taskPath(task, now): utf8.encode(task.encode())});
  Task order(String title, Order order, {String list = 'pedals'}) =>
      Task.create(
        title: title,
        now: now.subtract(const Duration(days: 2)),
      ).copyWith(list: list, order: order);

  push(
    order(
      'Fuzz enclosures',
      const Order(
        vendor: 'Tayda',
        number: 'TE-2207346',
      ).withPackage(Package.track('9400111899223397846185', eta: today)),
    ),
  );
  push(
    order('Pots and knobs', const Order(vendor: 'Small Bear', number: '58231')),
  );
  push(
    order(
      'Bass strings',
      const Order(
        vendor: 'StewMac',
        status: OrderStatus.delivered,
      ).withPackage(Package.track('1Z999AA10123456784')),
    ).complete(now.subtract(const Duration(days: 1))),
  );
}

/// A test that draws with shadows, as the app does.
/// A food log and an exercise log with two weeks in them.
(Tracker, Tracker) _logs() {
  var food = Tracker(
    id: 'food',
    name: 'Food',
    kind: TrackerKind.food,
    target: '2000kcal 250c 120p 70f',
    order: 3,
  );
  var gym = Tracker(
    id: 'gym',
    name: 'Gym',
    kind: TrackerKind.exercise,
    every: const Duration(days: 2),
    unit: 'lb',
    order: 4,
  );
  const meals = [
    (
      8,
      'Oatmeal with berries',
      Nutrition(kcal: 320, carbs: 54, protein: 11, fat: 6),
    ),
    (
      12,
      'Chicken salad',
      Nutrition(kcal: 450, carbs: 18, protein: 38, fat: 24),
    ),
    (15, 'Coffee', Nutrition.none),
    (
      19,
      'Salmon, rice and greens',
      Nutrition(kcal: 640, carbs: 62, protein: 40, fat: 22),
    ),
  ];
  for (var day = 13; day >= 0; day--) {
    final morning = DateTime(now.year, now.month, now.day - day);
    for (final (hour, what, nutrition) in meals) {
      final at = morning.add(Duration(hours: hour, minutes: day * 3 % 25));
      if (at.isAfter(now) || (day % 5 == 3 && hour == 15)) continue;
      food = food.log(
        at,
        note: foodText(
          what,
          nutrition.isEmpty ? nutrition : nutrition + Nutrition(kcal: day * 12),
        ),
      );
    }
    if (day % 2 == 1) {
      gym = gym.log(
        morning.add(const Duration(hours: 7)),
        note: exerciseText('Walk', minutes: 30 + day % 3 * 5),
      );
    } else {
      final at = morning.add(const Duration(hours: 9));
      final top = 225.0 - day * 5;
      gym = gym
          .log(
            at,
            note: exerciseText(
              'Squat',
              minutes: 20,
              sets: [
                const ExerciseSet(5, 135),
                for (var i = 0; i < 3; i++) ExerciseSet(5, top),
              ],
            ),
          )
          .log(
            at.add(const Duration(minutes: 25)),
            note: exerciseText(
              'Pull-up',
              sets: List.filled(3, const ExerciseSet(8)),
            ),
          );
    }
  }
  return (food, gym);
}

void shotTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

Future<void> pump(
  WidgetTester tester,
  TestApp app, {
  Size size = desktop,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: ProviderScope(
        overrides: [
          environmentProvider.overrideWithValue(app.environment),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const GeasApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Writes the whole window to `<outDir>/<name>.png`.
Future<void> shot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  final element = find.byKey(_frame).evaluate().single;
  final bytes = await tester.runAsync(() async {
    final image = await captureImage(element);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  File('$outDir/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}

/// Roboto and the Material icons from the Flutter SDK, so text and icons
/// draw as they do in the app instead of as test boxes.
Future<void> _loadFonts() async {
  var dir = File(Platform.resolvedExecutable).parent;
  while (!Directory('${dir.path}/artifacts/material_fonts').existsSync()) {
    if (dir.parent.path == dir.path) {
      throw StateError(
        'No material_fonts above ${Platform.resolvedExecutable}',
      );
    }
    dir = dir.parent;
  }
  final fonts = '${dir.path}/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      final data = File(file).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(data)));
    }
    await loader.load();
  }

  await load('Roboto', [
    for (final face in ['Regular', 'Medium', 'Bold', 'Italic', 'Light'])
      '$fonts/Roboto-$face.ttf',
  ]);
  await load('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
  const menlo = '/System/Library/Fonts/Menlo.ttc';
  if (File(menlo).existsSync()) await load('monospace', [menlo]);
}

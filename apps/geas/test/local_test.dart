import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/state/environment.dart';
import 'package:geas/state/sync.dart';
import 'package:geas_core/geas_core.dart';

import 'harness.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> useThisDevice(WidgetTester tester) async {
    await app.pump(tester);
    await tap(tester, find.text('Use this device only'));
  }

  Future<void> addTask(WidgetTester tester, String title) async {
    await tester.enterText(find.byType(TextField).first, title);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('setup can skip the repo and the token', (tester) async {
    await useThisDevice(tester);
    expect(find.text('Inbox'), findsWidgets);
    expect(find.text('On this device only'), findsOneWidget);
    expect(find.byTooltip('Sync now'), findsNothing);
    expect(app.config.config!.repo, RepoRef.local);
    expect(app.config.config!.device, 'testbox');
    expect(app.config.config!.toJson(), {'host': 'local', 'device': 'testbox'});
    expect(app.tokens.tokens, isEmpty);
    expect(app.openedUrls, isEmpty);
  });

  testWidgets('tasks are saved on the device and nothing is sent', (
    tester,
  ) async {
    await useThisDevice(tester);
    await addTask(tester, 'Water the plants');
    await tester.pump(syncDelay);
    await tester.pumpAndSettle();
    expect(find.text('Water the plants'), findsOneWidget);
    expect(find.text('On this device only'), findsOneWidget);
    expect(app.onDevice.working.files.keys.single, startsWith('tasks/'));
    expect(app.github.head, isNull);
    expect(app.local.working.files, isEmpty);
  });

  testWidgets('a saved config for this device only opens straight to the '
      'tasks', (tester) async {
    app.config.config = AppConfig.fromJson(const {
      'host': 'local',
      'device': 'phone',
    });
    await app.pump(tester);
    expect(find.text('Set up Geas'), findsNothing);
    expect(find.text('On this device only'), findsOneWidget);
  });

  testWidgets('Settings offers to connect a repo, and the tasks go with it', (
    tester,
  ) async {
    await useThisDevice(tester);
    await addTask(tester, 'Made before there was a repo');
    await tester.pump(syncDelay);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    // No token, nothing to disconnect from, and no sync to schedule.
    expect(find.text('Last sync'), findsNothing);
    expect(find.text('GitHub token'), findsNothing);
    expect(find.text('Disconnect'), findsNothing);
    await tap(tester, find.widgetWithText(FilledButton, 'Connect'));
    expect(find.text('Connect a repo'), findsOneWidget);
    expect(find.text('Use this device only'), findsNothing);

    await tester.enterText(field('GitHub account'), 'drl');
    await tester.ensureVisible(field('Paste the token'));
    await tester.enterText(field('Paste the token'), goodToken);
    await tester.pump();
    await tap(tester, find.widgetWithText(FilledButton, 'Connect').last);
    await tester.pump(syncDelay);
    await tester.pumpAndSettle();

    expect(app.config.config!.repo, repo);
    expect(app.config.config!.device, 'testbox');
    expect(app.onDevice.working.files, isEmpty);
    expect(
      app.github.files.keys.where((path) => path.startsWith('tasks/')),
      hasLength(1),
    );
    expect(find.text('GitHub token'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
  });
}

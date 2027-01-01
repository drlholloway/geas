import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/features/shell/sidebar.dart';
import 'package:geas/state/environment.dart';
import 'package:geas/state/updates.dart';
import 'package:geas_core/geas_core.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final _page = Uri.parse(
  'https://github.com/drlholloway/geas/releases/tag/v9.10.0',
);

void main() {
  late TestApp app;
  var asked = 0;

  setUp(() async {
    asked = 0;
    app = TestApp();
    await app.seed();
    app.latestRelease = () async {
      asked++;
      return Release('9.10.0', _page);
    };
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Check for new versions'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }

  UpdateCheck updates(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Sidebar)))
          .read(updateProvider.notifier);

  testWidgets('a newer release shows in the sidebar and in Settings', (
    tester,
  ) async {
    await app.pump(tester);
    expect(asked, 1);
    await tester.tap(find.text('Geas 9.10.0 is out. Get it'));
    expect(app.openedUrls, [_page]);

    await openSettings(tester);
    await tester.tap(find.text('Geas 9.10.0 is out'));
    expect(app.openedUrls, [_page, _page]);
  });

  testWidgets('the same or an older release says nothing', (tester) async {
    app.latestRelease = () async => Release('9.9.9', _page);
    await app.pump(tester);
    expect(find.textContaining('is out'), findsNothing);

    app.latestRelease = () async => Release('9.9.8', _page);
    await updates(tester).check(force: true);
    await tester.pumpAndSettle();
    expect(find.textContaining('is out'), findsNothing);
  });

  testWidgets('it asks once a day at most, unless told to', (tester) async {
    await app.pump(tester);
    await updates(tester).check();
    expect(asked, 1);
    await updates(tester).check(force: true);
    expect(asked, 2);
  });

  testWidgets('no answer is no news', (tester) async {
    app.latestRelease = () async => null;
    await app.pump(tester);
    expect(find.textContaining('is out'), findsNothing);
  });

  testWidgets('no connection is no news, and doesn\'t count as today\'s', (
    tester,
  ) async {
    app.latestRelease = () async {
      asked++;
      throw const SocketException('offline');
    };
    await app.pump(tester);
    expect(asked, 1);
    expect(find.textContaining('is out'), findsNothing);
    expect(tester.takeException(), isNull);
    await updates(tester).check();
    expect(asked, 2);
  });

  testWidgets('turning the check off stops it and clears the notice', (
    tester,
  ) async {
    await app.pump(tester);
    await openSettings(tester);
    await tester.tap(find.text('Check for new versions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is out'), findsNothing);
    expect(app.config.config!.toJson()['update_check'], isFalse);
    await updates(tester).check(force: true);
    expect(asked, 1);

    // And on again looks straight away.
    await tester.tap(find.text('Check for new versions'));
    await tester.pumpAndSettle();
    expect(asked, 2);
    expect(find.text('Geas 9.10.0 is out'), findsOneWidget);
    expect(app.config.config!.toJson().containsKey('update_check'), isFalse);
  });

  testWidgets('a device set not to check never asks', (tester) async {
    app.config.config = AppConfig.fromJson({
      ...app.config.config!.toJson(),
      'update_check': false,
    });
    await app.pump(tester);
    expect(asked, 0);
    expect(find.textContaining('is out'), findsNothing);
  });

  testWidgets('where there is no asking, Settings has no switch', (
    tester,
  ) async {
    app.latestRelease = null;
    await app.pump(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Source code'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Check for new versions'), findsNothing);
  });
}

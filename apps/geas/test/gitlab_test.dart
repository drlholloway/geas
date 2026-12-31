import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/state/environment.dart';
import 'package:geas/state/sync.dart';
import 'package:geas_core/geas_core.dart';
import 'package:geas_core/testing.dart';

import 'harness.dart';

final _hosted = RepoRef.parse('team/sub/geas-data', host: Host.gitlab);
final _own = RepoRef.parse(
  'drl/geas-data',
  host: Host.parse('gitlab', 'https://git.example.com'),
);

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

  Future<void> chooseGitLab(WidgetTester tester) async {
    await app.pump(tester);
    await tap(tester, find.text('GitLab'));
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), text);
    await tester.pump();
  }

  testWidgets('setup on gitlab.com: its forms, its words, connected', (
    tester,
  ) async {
    await chooseGitLab(tester);
    expect(field('GitHub account'), findsNothing);
    expect(find.textContaining('A private GitLab project'), findsOneWidget);
    expect(find.textContaining('the scope (api'), findsOneWidget);
    expect(
      find.text('Pick an expiry date; GitLab allows up to a year.'),
      findsOneWidget,
    );

    await enter(tester, 'GitLab user or group', 'team/sub');
    expect(
      find.textContaining('Name the project geas-data, put it under team/sub'),
      findsOneWidget,
    );
    await tap(tester, find.text('Create it on GitLab'));
    await tap(tester, find.text('Open the token form'));
    expect(
      '${app.openedUrls.first}',
      'https://gitlab.com/projects/new#blank_project',
    );
    expect(app.openedUrls.last.path, '/-/user_settings/personal_access_tokens');
    expect(app.openedUrls.last.queryParameters['scopes'], 'api');

    await enter(tester, 'Paste the token', goodToken);
    await tap(tester, find.text('Connect'));
    expect(find.text('Inbox'), findsWidgets);
    expect(app.config.config!.repo, _hosted);
    expect(app.config.config!.toJson(), {
      'repo': 'team/sub/geas-data',
      'host': 'gitlab',
      'device': 'testbox',
    });
    expect(app.tokens.tokens[_hosted], goodToken);
    expect(app.connectedRepos, everyElement(_hosted));
    expect(app.github.files.keys, contains(repoConfigPath));

    // Settings names the host and links to the project there.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('gitlab.com/team/sub/geas-data'), findsOneWidget);
    expect(find.text('GitLab token'), findsOneWidget);
    await tester.tap(find.text('Data repo'));
    expect('${app.openedUrls.last}', 'https://gitlab.com/team/sub/geas-data');
  });

  testWidgets('a self-hosted server: its address, checked as it\'s typed', (
    tester,
  ) async {
    await chooseGitLab(tester);
    await enter(tester, 'GitLab user or group', 'drl');
    await enter(tester, 'Server', 'https://');
    expect(find.text('That isn\'t a server address.'), findsOneWidget);
    await enter(tester, 'Paste the token', goodToken);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Connect'))
          .onPressed,
      isNull,
    );

    await enter(tester, 'Server', 'git.example.com');
    expect(find.text('That isn\'t a server address.'), findsNothing);
    await tap(tester, find.text('Open the token form'));
    expect(app.openedUrls.last.host, 'git.example.com');
    await tap(tester, find.text('Connect'));
    expect(app.config.config!.repo, _own);
    expect(app.config.config!.toJson()['url'], 'https://git.example.com');
  });

  testWidgets('a saved GitLab config opens to the tasks and syncs there', (
    tester,
  ) async {
    await initDataRepo(app.github);
    app.tokens.tokens[_own] = goodToken;
    app.config.config = AppConfig.fromJson(const {
      'repo': 'drl/geas-data',
      'host': 'gitlab',
      'url': 'https://git.example.com',
      'device': 'phone',
    });
    await app.pump(tester);
    expect(find.text('Synced just now'), findsOneWidget);
    expect(app.connectedRepos, everyElement(_own));
  });

  testWidgets('the token advice is GitLab\'s', (tester) async {
    final project = RepoRef.parse('drl/geas-data', host: Host.gitlab);
    app.otherToken = (_) => FakeRemote(repo: project)..access = null;
    await chooseGitLab(tester);
    await enter(tester, 'GitLab user or group', 'drl');
    await enter(tester, 'Paste the token', 'glpat-wrong');
    await tap(tester, find.text('Connect'));
    expect(
      find.textContaining('the token\'s account is a member of the project'),
      findsOneWidget,
    );
  });

  test('sync errors name the host', () {
    expect(
      describeSyncError(const RemoteException(401, 'x'), _hosted),
      'GitLab rejected the token. It may have expired.',
    );
    expect(
      describeSyncError(const RemoteException(403, 'x'), _hosted),
      contains('the api scope'),
    );
    expect(
      describeSyncError(const RemoteException(403, 'x'), repo),
      contains('Contents read and write'),
    );
    expect(
      describeSyncError(const RemoteException(500, 'boom'), _own),
      'GitLab said: boom.',
    );
  });
}

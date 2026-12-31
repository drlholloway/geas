import 'dart:io';

import 'package:geas_cli/geas_cli.dart';
import 'package:geas_core/geas_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

final _hosted = RepoRef.parse('team/sub/geas-data', host: Host.gitlab);
final _own = RepoRef.parse('drl/geas-data',
    host: Host.parse('gitlab', 'https://git.example.com'));

void main() {
  late Harness geas;
  final expires = DateTime.utc(2027, 11, 10);

  setUp(() async {
    geas = await Harness.create();
    geas.github.access = RepoAccess(canWrite: true, tokenExpires: expires);
    geas.typedToken = 'glpat-new.01';
  });
  tearDown(() => geas.dispose());

  test('setup on gitlab.com: the project form, the token form, connected',
      () async {
    // gitlab, device, server, owner, project, then Enter once it exists.
    geas.answers.addAll(['gitlab', '', '', 'team/sub', '', '']);
    expect(await geas(['setup']), 0, reason: '${geas.err}');

    expect(
        geas.prompts,
        containsAllInOrder([
          'GitLab server [gitlab.com]: ',
          'GitLab user or group that owns it: ',
          'Project name [geas-data]: ',
          'Press Enter when gitlab.com/team/sub/geas-data exists. ',
        ]));
    expect(
        geas.openedUrls.first, 'https://gitlab.com/projects/new#blank_project');
    final token = Uri.parse(geas.openedUrls.last);
    expect(token.host, 'gitlab.com');
    expect(token.path, '/-/user_settings/personal_access_tokens');
    expect(token.queryParameters, {
      'name': 'Geas testbox 2026-11-09',
      'description': contains('team/sub/geas-data'),
      'scopes': 'api',
    });

    final out = '${geas.out}';
    expect(out, contains('set Visibility Level to Private'));
    expect(out, contains('the api scope'));
    expect(out, contains('1. Pick an expiry date'));
    expect(out, contains('Initialized gitlab.com/team/sub/geas-data'));
    expect(geas.connectedRepos, everyElement(_hosted));
    expect(await geas.tokens.read(_hosted), 'glpat-new.01');
    // Not the token of a GitHub repo of the same name.
    expect(
        await geas.tokens.read(const RepoRef('team/sub', 'geas-data')), isNull);

    final config = (await CliConfig.load(geas.configDir))!;
    expect((config.repo, config.tokenExpires), (_hosted, expires));
    expect(
      Directory(p.join(geas.dataDir, 'gitlab.com', 'team', 'sub', 'geas-data',
              'working'))
          .existsSync(),
      isTrue,
    );
  });

  test('setup on a self-hosted server asks for its address until it is one',
      () async {
    geas.answers.addAll(
        ['gitlab', 'mac', 'https://', 'git.example.com', 'drl', '', '']);
    expect(await geas(['setup']), 0, reason: '${geas.err}');
    expect('${geas.out}', contains('isn\'t a server address'));
    expect(geas.openedUrls.first,
        'https://git.example.com/projects/new#blank_project');
    expect(Uri.parse(geas.openedUrls.last).host, 'git.example.com');
    expect((await CliConfig.load(geas.configDir))!.repo, _own);
    expect(await geas.tokens.read(_own), 'glpat-new.01');
  });

  test('setup never runs gh for GitLab', () async {
    geas.programs = (exe, args) async => fail('ran $exe $args');
    geas.answers.addAll(['gitlab', '', '', 'drl', '', '']);
    expect(await geas(['setup']), 0, reason: '${geas.err}');
  });

  test('setup again offers what was saved, for the same host only', () async {
    await CliConfig(repo: _own, device: 'mac').save(geas.configDir);
    await geas.tokens.write(_own, 'glpat-old');
    geas.answers.addAll(['', '', '', '', '', '']);
    expect(await geas(['setup']), 0, reason: '${geas.err}');
    expect(
        geas.prompts,
        containsAllInOrder([
          'Keep tasks on github, gitlab, or local to this device [gitlab]: ',
          'GitLab server [git.example.com]: ',
          'GitLab user or group that owns it [drl]: ',
        ]));

    // Moving to GitHub doesn't offer the GitLab owner.
    geas.answers.addAll(['github', '', 'drl', '', '']);
    geas.typedToken = 'github_pat_new';
    expect(await geas(['setup']), 0, reason: '${geas.err}');
    expect(geas.prompts, contains('GitHub account that owns it: '));
    expect((await CliConfig.load(geas.configDir))!.repo, repo);
  });

  test('init takes --host and --url, and remembers them', () async {
    expect(await geas(['init', 'team/sub/geas-data', '--host', 'gitlab']), 0,
        reason: '${geas.err}');
    expect((await CliConfig.load(geas.configDir))!.repo, _hosted);
    // The saved host stands when the same repo is named again.
    expect(await geas(['init', 'team/sub/geas-data']), 0,
        reason: '${geas.err}');
    expect((await CliConfig.load(geas.configDir))!.repo, _hosted);

    // A repo on another server has no token here yet.
    geas.typedToken = 'glpat-own';
    expect(
        await geas(
            ['init', 'drl/geas-data', '--url', 'https://git.example.com']),
        0,
        reason: '${geas.err}');
    expect((await CliConfig.load(geas.configDir))!.repo, _own);
    expect(geas.connectedRepos.last, _own);
  });

  test('init refuses a nested owner on GitHub, and --url with it', () async {
    expect(await geas(['init', 'team/sub/geas-data']), 64);
    expect(
        await geas([
          'init', 'drl/geas-data', '--host', 'github', //
          '--url', 'https://ghe.example.com',
        ]),
        64);
    expect('${geas.err}', contains('--url is for a self-hosted GitLab'));
  });

  test('tasks sync, and errors name GitLab', () async {
    await geas(['init', 'team/sub/geas-data', '--host', 'gitlab']);
    expect(await geas(['add', 'From the CLI']), 0, reason: '${geas.err}');
    expect(geas.remoteTask('From the CLI').title, 'From the CLI');

    geas.client = _Refusing(_hosted);
    expect(await geas(['add', 'Later']), 1);
    expect('${geas.err}', contains('GitLab said: insufficient_scope.'));
    expect('${geas.err}', contains('The token needs the api scope'));
  });
}

class _Refusing implements RemoteRepo {
  _Refusing(this.repo);

  @override
  final RepoRef repo;

  @override
  String get branch => 'main';

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw const RemoteException(403, 'insufficient_scope');
}

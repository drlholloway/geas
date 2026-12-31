import 'dart:io';

import 'package:geas_cli/geas_cli.dart';
import 'package:geas_core/geas_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  late Harness geas;

  setUp(() async => geas = await Harness.create());
  tearDown(() => geas.dispose());

  test('before setup, commands say how to start', () async {
    expect(await geas(['ls']), 1);
    expect('${geas.err}', contains('geas init --local'));
  });

  test('init --local needs no repo and no token', () async {
    geas.typedToken = null;
    expect(await geas(['init', '--local']), 0, reason: '${geas.err}');
    expect('${geas.out}', contains('kept on this device only'));
    expect(geas.connections, isEmpty);
    expect(geas.tokens.tokens, isEmpty);

    final config = (await CliConfig.load(geas.configDir))!;
    expect(config.repo, RepoRef.local);
    expect(config.device, 'testbox');
    expect(await File(CliConfig.path(geas.configDir)).readAsString(),
        'host: local\ndevice: testbox\n');
    expect(await geas(['init', '--local', 'drl/geas-data']), 64);
  });

  test('tasks are added, listed and finished without ever connecting',
      () async {
    await geas(['init', '--local']);
    expect(await geas(['add', 'Water the plants']), 0, reason: '${geas.err}');
    expect(await geas(['ls']), 0);
    expect('${geas.out}', contains('Water the plants'));
    expect('${geas.err}', isEmpty);
    expect(geas.connections, isEmpty);
    expect(
      Directory(p.join(geas.dataDir, '_local', 'working', 'tasks')).listSync(),
      hasLength(1),
    );
  });

  test('sync says there is nothing to sync with', () async {
    await geas(['init', '--local']);
    expect(await geas(['sync']), 0);
    expect('${geas.out}', contains('nothing to sync'));
    expect(geas.connections, isEmpty);
  });

  test('setup offers this device only', () async {
    geas.answers.add('local');
    expect(await geas(['setup']), 0, reason: '${geas.err}');
    expect(geas.prompts.first,
        'Keep tasks on github, gitlab, or local to this device [github]: ');
    expect((await CliConfig.load(geas.configDir))!.repo, RepoRef.local);
    expect(geas.openedUrls, isEmpty);
  });

  test('setup asks again for an answer it doesn\'t know', () async {
    geas.answers.addAll(['dropbox', 'local']);
    expect(await geas(['setup']), 0, reason: '${geas.err}');
    expect('${geas.out}', contains('Answer one of: github, gitlab, local.'));
  });

  test('connecting a repo later takes what was on the device with it',
      () async {
    await geas(['init', '--local', '--device', 'mac']);
    await geas(['add', 'Made before there was a repo']);

    expect(await geas(['init', 'drl/geas-data']), 0, reason: '${geas.err}');
    expect('${geas.out}', contains('Moved what was on this device'));
    expect('${geas.out}', contains('Synced: 1 open task'));
    expect(geas.remoteTask('Made before there was a repo').title,
        'Made before there was a repo');
    final config = (await CliConfig.load(geas.configDir))!;
    expect(config.repo, repo);
    // The device keeps its name.
    expect(config.device, 'mac');
    expect(
      Directory(p.join(geas.dataDir, '_local', 'working')).existsSync() &&
          Directory(p.join(geas.dataDir, '_local', 'working'))
              .listSync(recursive: true)
              .whereType<File>()
              .isNotEmpty,
      isFalse,
    );

    expect(await geas(['init']), 0, reason: '${geas.err}');
  });

  test('a GitLab repo and a self-hosted address round-trip in the config',
      () async {
    final own = RepoRef.parse('team/sub/geas-data',
        host: Host.parse('gitlab', 'https://git.example.com'));
    await CliConfig(repo: own, device: 'mac').save(geas.configDir);
    expect(
        await File(CliConfig.path(geas.configDir)).readAsString(),
        'repo: team/sub/geas-data\n'
        'host: gitlab\n'
        'url: https://git.example.com\n'
        'device: mac\n');
    expect((await CliConfig.load(geas.configDir))!.repo, own);
  });
}

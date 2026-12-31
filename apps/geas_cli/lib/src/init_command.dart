import 'package:geas_core/geas_core.dart';

import 'command.dart';
import 'config.dart';
import 'connect_repo.dart';

class InitCommand extends GeasCommand {
  InitCommand(super.context) {
    argParser
      ..addOption('device',
          help: 'Name this device in sync commits (default: the hostname).')
      ..addOption('host',
          allowed: ['github', 'gitlab'],
          help: 'Where the repo is (default: github, or as saved for this '
              'repo).')
      ..addOption('url',
          help: 'A self-hosted GitLab\'s address, like '
              'https://gitlab.example.com.')
      ..addFlag('local',
          negatable: false,
          help: 'Keep tasks on this device only: no repo, no token and no '
              'sync.');
  }

  @override
  final name = 'init';

  @override
  final description =
      'Use an existing repo and token: write geas.yaml if the repo has none '
      'and make it this device\'s repo. For scripts; `geas setup` walks you '
      'through everything.';

  @override
  String get invocation => 'geas init [<owner/repo> [--host gitlab '
      '[--url <address>]] | --local] [--device <name>]';

  @override
  Future<int> run() async {
    if (rest.length > 1) usageException('Give the data repo as owner/repo.');
    final saved = await CliConfig.load(context.configDir);
    if (argResults!['local'] as bool) {
      if (rest.isNotEmpty) usageException('--local takes no repo.');
      await useLocal(context,
          device: argResults!['device'] as String? ??
              saved?.device ??
              context.hostname);
      return 0;
    }
    final RepoRef repo;
    if (rest.isEmpty) {
      if (saved == null || saved.repo.isLocal) {
        usageException('Give the data repo as owner/repo.');
      }
      repo = saved.repo;
    } else {
      final kind = argResults!['host'] as String?;
      final url = argResults!['url'] as String?;
      try {
        // The same path as before is the same repo unless told otherwise.
        final savedHere = saved != null &&
            !saved.repo.isLocal &&
            saved.repo.path == rest.single.trim();
        final host = kind == null && url == null && savedHere
            ? saved.repo.host
            : Host.parse(kind ?? (url == null ? null : 'gitlab'), url);
        if (host.address != null && host.kind != HostKind.gitlab) {
          usageException('--url is for a self-hosted GitLab.');
        }
        repo = RepoRef.parse(rest.single, host: host);
      } on FormatException catch (e) {
        usageException(e.message);
      }
    }

    // GEAS_TOKEN, then the stored token, then ask. Only an entered token
    // gets stored.
    var token = context.envToken ?? await context.tokens.read(repo);
    var entered = false;
    if (token == null || token.isEmpty) {
      token = context.promptToken();
      entered = true;
    }
    if (token == null || token.isEmpty) {
      usageException('No token. Set GEAS_TOKEN, or run `geas setup` '
          'in a terminal.');
    }

    await connectRepo(
      context,
      repo: repo,
      token: token,
      device: argResults!['device'] as String? ??
          // A device that kept its tasks to itself keeps its name.
          (saved != null && (saved.repo == repo || saved.repo.isLocal)
              ? saved.device
              : context.hostname),
      store: entered,
    );
    return 0;
  }
}

import 'package:geas_core/geas_core.dart';
import 'package:path/path.dart' as p;

import 'config.dart';
import 'context.dart';
import 'output.dart';

/// One command's view of the data repo: the config, the local copy, and
/// syncing it.
class Session {
  Session._(this.context, this.config, {required bool offline})
      : offline = offline || config.repo.isLocal,
        store = DirectoryStore(storeRoot(context.dataDir, config.repo));

  /// The session for the repo `geas init` set up.
  static Future<Session> open(GeasContext context,
      {required bool offline}) async {
    final config = await CliConfig.load(context.configDir);
    if (config == null) {
      throw const CliException(
          'Geas isn\'t set up yet. Run `geas setup`, or `geas init --local` '
          'to keep tasks on this device only.');
    }
    _warnIfTokenExpiring(context, config);
    return Session._(context, config, offline: offline);
  }

  /// Where the local copy of [repo] lives.
  static String storeRoot(String dataDir, RepoRef repo) =>
      p.joinAll([dataDir, ...repo.storePath]);

  final GeasContext context;
  final CliConfig config;
  final DirectoryStore store;

  /// Skip syncing; work on the local copy only. Always so on a device
  /// that keeps its tasks to itself.
  final bool offline;

  late Workspace workspace;
  Map<String, String>? _shortIds;

  /// Syncs unless offline, then loads the local copy. If GitHub can't be
  /// reached, says so and carries on with what's here.
  Future<void> pull() async {
    if (!offline) {
      try {
        await sync();
      } on Exception catch (e) {
        if (!isNetworkError(e) && e is! SyncRetriesExhaustedException) rethrow;
        _warn('${describeError(e, config.repo)} Using the local copy.');
      }
    }
    await reload();
  }

  /// Syncs a change this command made. A failure only warns: the change is
  /// saved here and goes out with the next sync.
  Future<void> push() async {
    if (offline) return;
    try {
      await sync();
    } on Exception catch (e) {
      _warn('Saved here, but sync failed. ${describeError(e, config.repo)} '
          'It will go out with the next sync.');
    }
  }

  /// Pulls, merges and pushes, reporting any conflicts. Uses [token] if
  /// given, otherwise [this.token].
  Future<SyncResult> sync({String? token}) async {
    final syncer = Syncer(
      remote: context.connect(config.repo, token ?? await this.token()),
      store: store,
      device: config.device,
      clock: context.clock,
    );
    final result = await syncer.sync();
    for (final conflict in result.conflicts) {
      final winner = conflict.keptLocal ? 'this device' : 'the other device';
      final fields =
          conflict.fields.isEmpty ? '' : ' (${conflict.fields.join(', ')})';
      _warn('Conflict in ${conflict.path}$fields: kept the version from '
          '$winner. The other one is saved in '
          '${p.join(store.root, 'conflicts.json')}.');
    }
    return result;
  }

  /// `GEAS_TOKEN`, otherwise the stored token.
  Future<String> token() async {
    final token = context.envToken ?? await context.tokens.read(config.repo);
    if (token == null || token.isEmpty) {
      throw CliException('No token for ${config.repo}. Set GEAS_TOKEN, '
          'run `geas init` again to store one, or use --offline.');
    }
    return token;
  }

  Future<void> reload() async {
    workspace = await Workspace.load(store.working);
    _shortIds = null;
  }

  /// The short form of [id], unique among every task.
  String shortId(String id) =>
      (_shortIds ??= shortIds(workspace.tasks.map((t) => t.id)))[id] ?? id;

  /// The task [input] names, as a full id or a unique suffix.
  Task resolveTask(String input) {
    try {
      return workspace
          .task(resolveId(input, workspace.tasks.map((t) => t.id)))!;
    } on UnknownIdException catch (e) {
      throw CliException('$e');
    } on AmbiguousIdException catch (e) {
      throw CliException('"${e.input}" matches more than one task: '
          '${e.matches.map(shortId).join(', ')}. Use more of the id.');
    }
  }

  /// The list [input] names, by id or name, ignoring case.
  TaskList resolveList(String input) {
    final lists = workspace.lists;
    final lower = input.trim().toLowerCase();
    for (final list in lists) {
      if (list.id == input) return list;
    }
    for (final list in lists) {
      if (list.id.toLowerCase() == lower || list.name.toLowerCase() == lower) {
        return list;
      }
    }
    throw CliException('No list "$input". The lists are: '
        '${lists.map((l) => l.id).join(', ')}.');
  }

  void _warn(String message) => context.err.writeln('geas: $message');
}

/// [e], from talking to [repo]'s host, as a sentence for the user.
String describeError(Object e, RepoRef repo) {
  final host = repo.host.kind;
  return switch (e) {
    _ when isNetworkError(e) => 'Couldn\'t reach ${host.label}.',
    RemoteException(:final statusCode, :final message) =>
      '${host.label} said: $message.${_hint(statusCode, host)}',
    _ => '$e',
  };
}

String _hint(int statusCode, HostKind host) => switch (statusCode) {
      401 => ' The token was rejected; check GEAS_TOKEN or run `geas init` '
          'with a new one.',
      403 when host == HostKind.gitlab =>
        ' The token needs the api scope, and a role that can push to the '
            'branch.',
      403 => ' The token needs Contents read and write access to the repo.',
      _ => '',
    };

/// Warns on stderr if the stored token expires within two weeks.
void _warnIfTokenExpiring(GeasContext context, CliConfig config) {
  final expires = config.tokenExpires;
  if (expires == null || context.envToken != null) return;
  final now = context.clock();
  final when = formatDate(LocalDate.of(expires.toLocal()));
  if (!expires.isAfter(now)) {
    context.err.writeln('geas: The token for ${config.repo} expired $when. '
        'Run `geas setup` to make a new one.');
  } else if (expires.difference(now) < const Duration(days: 14)) {
    final days = expires.difference(now).inDays;
    context.err.writeln('geas: The token for ${config.repo} expires '
        '${days == 0 ? 'today' : 'in $days ${days == 1 ? 'day' : 'days'}'} '
        '($when). Run `geas setup` to replace it.');
  }
}

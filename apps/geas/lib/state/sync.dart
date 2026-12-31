import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import 'conflicts.dart';
import 'environment.dart';
import 'session.dart';
import 'store.dart';
import 'sync_lock.dart';

/// How long after an edit the app syncs, so a burst of edits goes out as
/// one commit.
const syncDelay = Duration(seconds: 5);

/// How the last sync went.
class SyncStatus {
  const SyncStatus({
    this.syncing = false,
    this.lastSynced,
    this.error,
    this.offline = false,
    this.fixInSettings = false,
  });

  final bool syncing;
  final DateTime? lastSynced;

  /// Why the last sync failed, as a sentence; null if it worked.
  final String? error;

  /// The last sync failed because GitHub couldn't be reached.
  final bool offline;

  /// The token needs replacing.
  final bool fixInSettings;

  SyncStatus _started() => SyncStatus(
    syncing: true,
    lastSynced: lastSynced,
    error: error,
    offline: offline,
    fixInSettings: fixInSettings,
  );
}

/// Syncs the local copy with the data repo: when asked, and [syncDelay]
/// after edits. One sync at a time; asking during one runs another after.
class SyncController extends Notifier<SyncStatus> {
  Timer? _timer;
  Future<void>? _running;
  var _again = false;

  /// Held while this is syncing.
  SyncLock? _lock;

  @override
  SyncStatus build() {
    ref.watch(sessionProvider);
    ref.onDispose(() {
      _timer?.cancel();
      _lock?.release();
    });
    return const SyncStatus();
  }

  /// Syncs [syncDelay] from now, unless something else asks first.
  void schedule() {
    _timer?.cancel();
    _timer = Timer(syncDelay, sync);
  }

  Future<void> sync() async {
    _timer?.cancel();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final run = _running = _run();
    try {
      await run;
    } finally {
      _running = null;
    }
    if (_again && ref.mounted) {
      _again = false;
      await sync();
    }
  }

  Future<void> _run() async {
    final session = ref.read(sessionProvider);
    if (session == null) return;
    // Nothing to sync with: saving is all there is to do.
    if (session.repo.isLocal) {
      await ref.read(taskStoreProvider.notifier).flush();
      return;
    }
    final env = ref.read(environmentProvider);
    final clock = ref.read(clockProvider);
    final tasks = ref.read(taskStoreProvider.notifier);
    state = state._started();
    SyncStatus next;
    try {
      final token = await env.tokens.read(session.repo);
      if (token == null || token.isEmpty) {
        next = SyncStatus(
          lastSynced: state.lastSynced,
          error: 'This device has no token for ${session.repo}.',
          fixInSettings: true,
        );
      } else {
        await tasks.flush();
        // Waits out the widget's or Android's background sync.
        final lock = _lock = await SyncLock.acquire();
        try {
          await Syncer(
            remote: env.connect(session.repo, token),
            store: session.store,
            device: session.device,
            clock: clock,
          ).sync();
        } finally {
          lock.release();
        }
        await tasks.reload();
        next = SyncStatus(lastSynced: clock());
        if (ref.mounted) ref.invalidate(conflictsProvider);
      }
    } on Exception catch (e) {
      if (!ref.mounted) return;
      next = SyncStatus(
        lastSynced: state.lastSynced,
        error: describeSyncError(e, session.repo),
        offline: isNetworkError(e),
        fixInSettings:
            e is RemoteException &&
            const {401, 403, 404}.contains(e.statusCode),
      );
    }
    if (ref.mounted) state = next;
  }
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);

/// [e], from syncing with [repo], as a sentence.
String describeSyncError(Object e, RepoRef repo) {
  final host = repo.host.kind;
  return switch (e) {
    _ when isNetworkError(e) =>
      'Couldn\'t reach ${host.label}. Changes are saved here and go out '
          'with the next sync.',
    RemoteException(statusCode: 401) =>
      '${host.label} rejected the token. It may have expired.',
    RemoteException(statusCode: 403) when host == HostKind.gitlab =>
      'The token can\'t write to $repo. It needs the api scope, and a role '
          'that can push to the branch.',
    RemoteException(statusCode: 403) =>
      'The token can\'t write to $repo. It needs Contents read and write.',
    RemoteException(statusCode: 404) => 'The token can\'t see $repo.',
    RemoteException(:final message) => '${host.label} said: $message.',
    SyncRetriesExhaustedException() =>
      'Other devices kept syncing at the same moment. Try again.',
    _ => '$e',
  };
}

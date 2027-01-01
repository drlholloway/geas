import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import 'environment.dart';
import 'session.dart';
import 'store.dart';

/// How long one answer about the latest release stands.
const updateCheckEvery = Duration(hours: 24);

/// A release of Geas newer than this build, or null: none, not looked for
/// yet, or this device doesn't look.
class UpdateCheck extends Notifier<Release?> {
  DateTime? _asked;

  @override
  Release? build() {
    // Turning the check off takes the notice away with it.
    final on = ref.watch(
      configProvider.select((c) => c.value?.updateCheck ?? false),
    );
    if (!on) _asked = null;
    return on ? stateOrNull : null;
  }

  /// Asks GitHub for the latest release, at most once every
  /// [updateCheckEvery] unless [force]d. A failure is no news: the check
  /// is a courtesy, and the next one will do.
  Future<void> check({bool force = false}) async {
    final env = ref.read(environmentProvider);
    final latest = env.latestRelease;
    final on = ref.read(configProvider).value?.updateCheck ?? false;
    if (latest == null || !on || env.version.isEmpty) return;
    final now = ref.read(clockProvider)();
    final asked = _asked;
    if (!force && asked != null && now.difference(asked) < updateCheckEvery) {
      return;
    }
    _asked = now;
    try {
      final release = await latest();
      if (!ref.mounted) return;
      state = release != null && release.isNewerThan(env.version)
          ? release
          : null;
    } on Exception catch (e) {
      debugPrint('geas: update check: $e');
      // Try again sooner than a day from now.
      _asked = asked;
    }
  }
}

final updateProvider = NotifierProvider<UpdateCheck, Release?>(UpdateCheck.new);

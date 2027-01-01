import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geas/main.dart';
import 'package:geas/state/background_sync.dart';
import 'package:geas/state/environment.dart';
import 'package:geas/state/home_widget.dart';
import 'package:geas/state/reminders.dart';
import 'package:geas/state/store.dart';
import 'package:geas_core/geas_core.dart';
import 'package:geas_core/testing.dart';

import 'sample_data.dart';

const repo = RepoRef('drl', 'geas-data');
const goodToken = 'github_pat_good';

// A Sunday noon, so the sample data's relative dates are stable.
final now = DateTime(2026, 11, 8, 12);

/// The app wired to fakes: a GitHub repo, a token store, a config and a
/// local copy, all in memory.
class TestApp {
  TestApp({
    this.dataRepo = repo,
    this.hostname = 'testbox',
    this.version = '9.9.9',
  });

  /// The data repo, this device's name and the app's version.
  final RepoRef dataRepo;
  final String hostname;
  final String version;

  late final github = FakeRemote(repo: dataRepo);
  final tokens = MemoryTokenStore();
  final config = MemoryConfigStore();
  final local = MemoryStore();

  /// What a device that doesn't sync keeps.
  final onDevice = MemoryStore();
  final openedUrls = <Uri>[];

  /// The repo each connection was opened for.
  final connectedRepos = <RepoRef>[];

  /// The client for a token other than [goodToken]; by default one that
  /// can't see the repo.
  late RemoteRepo Function(String token) otherToken = (_) =>
      FakeRemote(repo: dataRepo)..access = null;

  /// Every client is unreachable, as offline.
  var offline = false;

  /// The Android home-screen widget; none unless a test sets one.
  FakeHomeWidget? homeWidget;

  /// Where reminders go; none unless a test sets one.
  FakeReminders? reminders;

  /// Answers the update check; none unless a test sets one.
  Future<Release?> Function()? latestRelease;

  /// Android's background scheduler; none unless a test sets one.
  FakeBackgroundScheduler? backgroundScheduler;

  AppEnvironment get environment => AppEnvironment(
    config: config,
    tokens: tokens,
    openStore: (repo) => repo.isLocal ? onDevice : local,
    connect: (repo, token) {
      connectedRepos.add(repo);
      return offline
          ? UnreachableGitHub()
          : token == goodToken
          ? github
          : otherToken(token);
    },
    openUrl: (url) async {
      openedUrls.add(url);
      return true;
    },
    hostname: hostname,
    homeWidget: homeWidget,
    backgroundScheduler: backgroundScheduler,
    reminders: reminders,
    version: version,
    // Looked up at each check, so a test can change the answer.
    latestRelease: latestRelease == null ? null : () => latestRelease!(),
  );

  /// The repo initialized with the sample tasks, and this device set up
  /// for it.
  Future<void> seed({DateTime? tokenExpires}) async {
    await initDataRepo(github);
    final sample = sampleStore(now);
    github.commit({
      for (final list in sample.lists)
        if (list.id != inboxId)
          'lists/${list.id}.yaml': utf8.encode(list.encode()),
      for (final task in sample.tasks)
        taskPath(task, now): utf8.encode(task.encode()),
      for (final tracker in sample.trackers)
        trackerPath(tracker.id): utf8.encode(tracker.encode()),
    }, message: 'sample');
    tokens.tokens[dataRepo] = goodToken;
    config.config = AppConfig(
      repo: dataRepo,
      device: hostname,
      tokenExpires: tokenExpires,
    );
  }

  /// Task titles in the remote repo.
  List<String> remoteTitles() => [
    for (final MapEntry(:key, :value) in github.files.entries)
      if (key.endsWith('.md') && !isTrackerPath(key))
        Task.parse(utf8.decode(value)).title,
  ];

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1200, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          environmentProvider.overrideWithValue(environment),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const GeasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// Reminders that keep what was scheduled.
class FakeReminders implements ReminderHost {
  /// Whether the system lets Geas show notifications.
  var allowed = true;
  var asked = 0;

  /// Every schedule set, oldest first.
  final schedules = <List<Reminder>>[];

  /// Titles in the latest schedule.
  List<String> get titles => [for (final r in schedules.last) r.title];

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allowed;
  }

  /// What was to stay on screen at each schedule, oldest first.
  final standing = <List<Reminder>>[];

  /// The reminder whose tap launches the app.
  ReminderTap? launchTap;

  final _taps = StreamController<ReminderTap>.broadcast();

  /// Taps the reminder for [key] at [at].
  void tap(String key, DateTime at) => _taps.add((key: key, at: at));

  @override
  Future<void> schedule(
    List<Reminder> upcoming, {
    List<Reminder> standing = const [],
  }) async {
    schedules.add(upcoming);
    this.standing.add(standing);
  }

  @override
  Stream<ReminderTap> get taps => _taps.stream;

  @override
  Future<ReminderTap?> launchedFrom() async => launchTap;
}

/// A background scheduler that keeps what it was asked for.
class FakeBackgroundScheduler implements BackgroundScheduler {
  /// Every setting applied, oldest first: whether it's on, and how often.
  final applied = <(bool, Duration)>[];

  @override
  String get where => 'In the background, even when Geas is closed.';

  @override
  Future<void> apply({required bool on, required Duration every}) async =>
      applied.add((on, every));
}

/// A GitHub that never answers.
class UnreachableGitHub implements RemoteRepo {
  @override
  Object? noSuchMethod(Invocation invocation) =>
      Future<Never>.error(const SocketException('Network is unreachable'));
}

/// A home-screen widget that keeps what it's shown and takes taps from the
/// test.
class FakeHomeWidget implements HomeWidgetHost {
  /// Every snapshot shown, decoded, oldest first.
  final shown = <Map<String, Object?>>[];

  /// The link the app is launched with.
  Uri? launchLink;

  final _clicks = StreamController<Uri>.broadcast();

  /// Taps [link] on the widget.
  void tap(String link) => _clicks.add(Uri.parse(link));

  /// Task titles in [quadrant] of the latest snapshot.
  List<String> titlesIn(String quadrant) {
    final quadrants = (shown.last['quadrants']! as List)
        .cast<Map<String, Object?>>();
    final q = quadrants.singleWhere((q) => q['key'] == quadrant);
    return [
      for (final t in (q['tasks']! as List).cast<Map<String, Object?>>())
        t['title']! as String,
    ];
  }

  @override
  Future<void> show(String snapshot) async =>
      shown.add((jsonDecode(snapshot) as Map).cast());

  /// Every Health snapshot shown, decoded, oldest first.
  final health = <Map<String, Object?>>[];

  /// The trackers in the latest Health snapshot, by id.
  Map<String, Map<String, Object?>> get trackers => {
    for (final t
        in (health.last['trackers']! as List).cast<Map<String, Object?>>())
      t['id']! as String: t,
  };

  @override
  Future<void> showHealth(String snapshot) async =>
      health.add((jsonDecode(snapshot) as Map).cast());

  @override
  Future<Uri?> launchedFrom() async => launchLink;

  @override
  Stream<Uri> get clicks => _clicks.stream;
}

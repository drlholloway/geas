import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../state/store.dart';
import '../shell/sidebar.dart';
import '../tasks/due_label.dart';
import 'exercise_log.dart';
import 'food_log.dart';
import 'health_section.dart';
import 'tracker_dialog.dart';

/// The day and time of [at] here: "Today 08:02", "Nov 12 20:15".
String whenLabel(DateTime at, DateTime now) {
  final t = at.toLocal();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '${dayLabel(LocalDate.of(t), now, short: true)} $hh:$mm';
}

/// What [tracker]'s log says at [now], a line each: when it was last
/// logged, then how often.
List<String> trackerLines(Tracker tracker, DateTime now) {
  final stats = TrackerStats.of(tracker, now);
  final last = stats.last;
  if (last == null) return const ['Nothing logged yet'];
  if (tracker.kind == TrackerKind.food) {
    final food = FoodStats.of(tracker, now);
    final target = foodTarget(tracker);
    return [
      'Logged ${spanLabel(stats.sinceLast!)} ago  ·  ${whenLabel(last, now)}',
      if (!target.isEmpty)
        'Today: ${food.today.against(target)}'
      else if (!food.today.isEmpty)
        'Today: ${food.today.label}'
      else
        stats.today == 0
            ? 'Nothing logged today'
            : '${stats.today} logged today',
      if (food.weekAverage case final average? when food.weekDays > 1)
        'A day this week: ${average.label}',
    ];
  }
  if (tracker.kind == TrackerKind.exercise) {
    final exercise = ExerciseStats.of(tracker, now);
    final unit = weightUnit(tracker);
    final today = exerciseLabel(exercise.today, unit);
    final week = exerciseLabel(exercise.week, unit);
    final days = exercise.activeDays;
    return [
      'Logged ${spanLabel(stats.sinceLast!)} ago  ·  ${whenLabel(last, now)}',
      if (today.isNotEmpty)
        'Today: $today'
      else
        stats.today == 0
            ? 'Nothing logged today'
            : '${stats.today} logged today',
      if (days > 0)
        'This week: ${['$days ${days == 1 ? 'day' : 'days'}', if (week.isNotEmpty) week].join(' · ')}',
    ];
  }
  final gap = stats.averageGap;
  final often = tracker.kind == TrackerKind.sensor
      ? [
          if (wearDay(tracker, now) case final day?) 'D${day.substring(1)}',
          if (gap != null) 'lasts ${spanLabel(gap)} on average',
        ]
      : switch (tracker.unit) {
          // Measured: how much, not how many times.
          final unit? => [
            '${formatAmount(stats.amountToday!)} $unit today',
            '${oneDecimal(stats.amountPerDayWeek!)} $unit a day this week',
          ],
          null => [
            '${stats.today} today',
            '${oneDecimal(stats.perDayWeek!)} a day this week',
            if (stats.count > stats.week)
              '${oneDecimal(stats.perDayMonth!)} a day over 30 days',
          ],
        };
  return [
    '${tracker.kind.done} ${spanLabel(stats.sinceLast!)} ago  ·  '
        '${whenLabel(last, now)}',
    if (often.isNotEmpty) often.join('  ·  '),
  ];
}

/// "Over on calories and carbs today" for a food log past a daily target
/// that's worth staying under; else null.
String? overLine(Tracker tracker, DateTime now) {
  if (tracker.kind != TrackerKind.food) return null;
  final over = FoodStats.of(tracker, now).today.overLabel(foodTarget(tracker));
  return over == null ? null : '$over today';
}

/// "Next due Today 20:00", or "Due since Yesterday 09:00" once that's
/// passed; null for a tracker with no `every` or nothing logged.
({String text, bool overdue})? dueLine(Tracker tracker, DateTime now) {
  final due = TrackerStats.of(tracker, now).nextDue;
  if (due == null) return null;
  final overdue = due.isBefore(now);
  return (
    text: '${overdue ? 'Due since' : 'Next due'} ${whenLabel(due, now)}',
    overdue: overdue,
  );
}

/// The icon for a kind of tracker.
IconData kindIcon(TrackerKind kind) => switch (kind) {
  TrackerKind.med => Icons.medication_outlined,
  TrackerKind.sensor => Icons.sensors,
  TrackerKind.food => Icons.restaurant_outlined,
  TrackerKind.exercise => Icons.fitness_center,
};

/// Logs [tracker]: now, with an undo, or for a food or exercise log by
/// asking what was eaten or done.
void logTracker(BuildContext context, WidgetRef ref, Tracker tracker) =>
    switch (tracker.kind) {
      TrackerKind.food => logFood(context, ref, tracker),
      TrackerKind.exercise => logExercise(context, ref, tracker),
      _ => logNow(context, ref, tracker),
    };

/// Logs [tracker] now and offers to undo it.
void logNow(BuildContext context, WidgetRef ref, Tracker tracker) {
  final store = ref.read(taskStoreProvider.notifier);
  final entry = store.logTracker(tracker.id);
  final now = ref.read(clockProvider)();
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '${tracker.kind.done} ${tracker.name} at ${whenLabel(entry.at, now)}',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () =>
              store.editTracker(tracker.id, (t) => t.withoutEntry(entry)),
        ),
      ),
    );
}

/// Medications and sensors, food logs and exercise logs, a tab each: when
/// each was last logged and how often, with a button to log it now.
class HealthScreen extends ConsumerStatefulWidget {
  const HealthScreen({super.key});

  @override
  ConsumerState<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends ConsumerState<HealthScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  HealthSection get _section => HealthSection.values[_tabs.index];

  @override
  void initState() {
    super.initState();
    final section =
        ref.read(healthSectionProvider) ??
        HealthSection.first(ref.read(taskStoreProvider).trackers);
    _tabs = TabController(
      length: HealthSection.values.length,
      initialIndex: section.index,
      vsync: this,
    )..addListener(_changed);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _changed() {
    ref.read(healthSectionProvider.notifier).show(_section);
    // The add button comes and goes with the tab.
    setState(() {});
  }

  /// Adds a tracker, starting on this tab's kind, and shows the tab the
  /// new one is in.
  Future<void> _add() async {
    final created = await addTracker(context, ref, kind: _section.adds);
    if (created == null || !mounted) return;
    _tabs.animateTo(HealthSection.of(created.kind).index);
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(taskStoreProvider);
    final now = ref.watch(clockProvider)();
    final narrow = MediaQuery.sizeOf(context).width < sidebarBreakpoint;
    // Those in no folder first, then each folder's, in the order the
    // sidebar shows the folders.
    final all = [
      ...store.trackers.where((t) => store.folderById(t.folder) == null),
      for (final (:folder, depth: _) in folderTree(store.folders))
        ...store.trackers.where((t) => t.folder == folder.id),
    ];
    bool inSection(Tracker tracker, HealthSection section) =>
        HealthSection.of(tracker.kind) == section;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Health'),
        bottom: TabBar(
          controller: _tabs,
          // Tabs the width of the screen on a phone, of their names beside
          // the sidebar.
          isScrollable: !narrow,
          tabAlignment: narrow ? TabAlignment.fill : TabAlignment.start,
          tabs: [
            for (final section in HealthSection.values)
              Tab(text: section.label),
          ],
        ),
      ),
      drawer: narrow ? const Drawer(child: Sidebar()) : null,
      // An empty tab has its own button to add the first.
      floatingActionButton: all.any((t) => inSection(t, _section))
          ? FloatingActionButton(
              tooltip: 'Track something',
              onPressed: _add,
              child: const Icon(Icons.add),
            )
          : null,
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final section in HealthSection.values)
            _SectionList(
              section: section,
              shown: [
                for (final t in all)
                  if (inSection(t, section)) t,
              ],
              now: now,
              onAdd: _add,
              // The other tabs' trackers keep their places among these.
              onReorder: (moved) {
                final next = moved.iterator;
                ref.read(taskStoreProvider.notifier).reorderTrackers([
                  for (final t in all)
                    if (inSection(t, section))
                      (next..moveNext()).current.id
                    else
                      t.id,
                ]);
              },
            ),
        ],
      ),
    );
  }
}

/// One tab of Health: its trackers as cards, under their folders' names.
class _SectionList extends ConsumerWidget {
  const _SectionList({
    required this.section,
    required this.shown,
    required this.now,
    required this.onAdd,
    required this.onReorder,
  });

  final HealthSection section;
  final List<Tracker> shown;
  final DateTime now;
  final VoidCallback onAdd;

  /// Called with [shown] in its new order when a card is dragged.
  final void Function(List<Tracker> moved) onReorder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(taskStoreProvider);
    final theme = Theme.of(context);
    Folder? folderOf(Tracker tracker) => store.folderById(tracker.folder);

    if (shown.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                section.empty,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: Text(section.addLabel),
              ),
            ],
          ),
        ),
      );
    }
    return ReorderableListView(
      // Room for the add button over the last card.
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
      // Each card has its own handle, so a tap or scroll that starts
      // on a card never picks it up.
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, _) => child,
      // The new order is kept as shown. A card stays in its folder,
      // so one dropped among another folder's cards goes back to
      // its own, in its new place there.
      onReorderItem: (from, to) {
        final moved = [...shown];
        moved.insert(to, moved.removeAt(from));
        onReorder(moved);
      },
      children: [
        for (final (index, tracker) in shown.indexed)
          Align(
            key: ValueKey(tracker.id),
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The first card of each folder carries its name.
                  if (folderOf(tracker) case final folder?
                      when index == 0 ||
                          folderOf(shown[index - 1])?.id != folder.id)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            folderPathName(folder, store.folders),
                            style: theme.textTheme.titleSmall!.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  _TrackerCard(
                    tracker: tracker,
                    now: now,
                    index: index,
                    movable: shown.length > 1,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TrackerCard extends ConsumerWidget {
  const _TrackerCard({
    required this.tracker,
    required this.now,
    required this.index,
    required this.movable,
  });

  final Tracker tracker;
  final DateTime now;

  /// Where it is in the list, for its drag handle; [movable] unless it's
  /// the only one.
  final int index;
  final bool movable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: colors.onSurfaceVariant,
    );
    final due = dueLine(tracker, now);
    final sensor = tracker.kind == TrackerKind.sensor;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/health/${tracker.id}'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(movable ? 4 : 16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (movable)
                    ReorderableDragStartListener(
                      index: index,
                      child: Tooltip(
                        message: 'Drag to reorder',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 8, 8),
                            child: Icon(
                              Icons.drag_indicator,
                              size: 20,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 12),
                    child: Icon(kindIcon(tracker.kind), color: colors.primary),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tracker.name, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        for (final line in trackerLines(tracker, now))
                          Text(line, style: muted),
                        if (overLine(tracker, now) case final over?)
                          Text(
                            over,
                            style: muted.copyWith(
                              color: warningColor(colors),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (due != null)
                          Text(
                            due.text,
                            style: due.overdue
                                ? muted.copyWith(
                                    color: warningColor(colors),
                                    fontWeight: FontWeight.w600,
                                  )
                                : muted,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => logTracker(context, ref, tracker),
                    child: Text(tracker.kind.action),
                  ),
                ],
              ),
              if (!sensor && tracker.entries.isNotEmpty) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: EdgeInsets.only(left: movable ? 12 : 0),
                  child: DailyBars(
                    tracker: tracker,
                    now: now,
                    days: 14,
                    height: 32,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How many times [tracker] was logged on each of the last [days] days, or
/// how much if it has a unit, or the calories for a food log: one
/// thin bar a day, today on the right. Hover or long-press a bar for its
/// day and count.
class DailyBars extends StatelessWidget {
  const DailyBars({
    super.key,
    required this.tracker,
    required this.now,
    required this.days,
    this.height = 64,
  });

  final Tracker tracker;
  final DateTime now;
  final int days;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Calories each day for a food log, how much for a tracker with a unit,
    // else how many times.
    final food = tracker.kind == TrackerKind.food;
    // Minutes each day for an exercise log, unless none of these days has
    // any (sets alone were logged): then how many exercises.
    final minutes = tracker.kind == TrackerKind.exercise
        ? dailyMinutes(tracker, now, days: days)
        : null;
    final timed = minutes != null && minutes.any((m) => m > 0);
    final unit = food
        ? 'kcal'
        : minutes != null
        ? (timed ? 'min' : null)
        : tracker.unit;
    final counts = food
        ? [
            for (final n in dailyNutrition(tracker, now, days: days))
              n.kcal ?? 0.0,
          ]
        : timed
        ? minutes
        : unit == null
        ? [for (final c in dailyCounts(tracker, now, days: days)) c.toDouble()]
        : dailyAmounts(tracker, now, days: days);
    final top = counts.fold(0.0, (m, c) => c > m ? c : m);
    final most = top == 0 ? 1.0 : top;
    String amount(double value) =>
        unit == null ? formatAmount(value) : '${formatAmount(value)} $unit';
    final today = LocalDate.of(now);
    final label = theme.textTheme.labelSmall!.copyWith(
      color: colors.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < days; i++)
                Expanded(
                  child: Tooltip(
                    message:
                        '${dayLabel(today.addDays(i - days + 1), now, short: true)}'
                        ': ${amount(counts[i])}',
                    waitDuration: Duration.zero,
                    child: Container(
                      // The whole column is the hover target, not just the bar.
                      height: height,
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      color: Colors.transparent,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 20),
                        // A day with none still shows as a stub on the baseline.
                        height: counts[i] == 0 ? 2 : height * counts[i] / most,
                        decoration: BoxDecoration(
                          color: counts[i] == 0
                              ? colors.outlineVariant
                              : colors.primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              dayLabel(today.addDays(1 - days), now, short: true),
              style: label,
            ),
            Text('most in a day: ${amount(top)}', style: label),
            Text('Today', style: label),
          ],
        ),
      ],
    );
  }
}

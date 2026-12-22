import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../state/store.dart';
import '../tasks/due_label.dart';
import 'health_screen.dart';
import 'log_time.dart';
import 'tracker_screen.dart';

/// Asks what was done, how long it took and any sets, then logs it in
/// [tracker]. With [editing], changes that entry instead.
Future<void> logExercise(
  BuildContext context,
  WidgetRef ref,
  Tracker tracker, {
  ExerciseEntry? editing,
}) async {
  final saved = await showDialog<({String text, DateTime? at})>(
    context: context,
    builder: (context) => _ExerciseDialog(
      known: knownExercises(tracker),
      unit: weightUnit(tracker),
      editing: editing,
      now: ref.read(clockProvider)(),
    ),
  );
  if (saved == null) return;
  final at = saved.at ?? editing?.at ?? ref.read(clockProvider)();
  ref
      .read(taskStoreProvider.notifier)
      .editTracker(
        tracker.id,
        (t) => (editing == null ? t : t.withoutEntry(editing.entry)).log(
          at,
          note: saved.text,
        ),
      );
}

/// The fields of one set in the dialog.
class _SetRow {
  _SetRow([ExerciseSet? set])
    : reps = TextEditingController(text: set == null ? '' : '${set.reps}'),
      weight = TextEditingController(
        text: set?.weight == null ? '' : formatAmount(set!.weight!),
      );

  final TextEditingController reps, weight;

  void dispose() {
    reps.dispose();
    weight.dispose();
  }
}

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog({
    required this.known,
    required this.unit,
    required this.now,
    this.editing,
  });

  /// What's been logged before, offered while typing.
  final List<ExerciseEntry> known;

  /// What weights are in.
  final String unit;
  final DateTime now;

  /// The entry being changed, or null for a new one.
  final ExerciseEntry? editing;

  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  TextEditingController? _name;
  late final _minutes = TextEditingController(
    text: switch (widget.editing?.minutes) {
      null => '',
      final minutes => formatAmount(minutes),
    },
  );
  late final _sets = [
    for (final set in widget.editing?.sets ?? const <ExerciseSet>[])
      _SetRow(set),
  ];

  /// When it was done, if that's been set here.
  DateTime? _at;
  String? _error;

  @override
  void dispose() {
    _minutes.dispose();
    for (final row in _sets) {
      row.dispose();
    }
    super.dispose();
  }

  /// Starts from how [known] went last time.
  void _fill(ExerciseEntry known) {
    for (final row in _sets) {
      row.dispose();
    }
    setState(() {
      _minutes.text = known.minutes == null ? '' : formatAmount(known.minutes!);
      _sets
        ..clear()
        ..addAll([for (final set in known.sets) _SetRow(set)]);
      _error = null;
    });
  }

  /// Adds a set like the last one.
  void _addSet() {
    final last = _sets.lastOrNull;
    setState(() {
      _sets.add(
        _SetRow()
          ..reps.text = last?.reps.text ?? ''
          ..weight.text = last?.weight.text ?? '',
      );
    });
  }

  Future<void> _pickTime() async {
    final now = widget.now;
    final at = await pickLogTime(
      context,
      now: now,
      from: _at ?? widget.editing?.at.toLocal() ?? now,
      helpText: 'When did you do it?',
    );
    if (at == null || !mounted) return;
    setState(() {
      if (at.isAfter(now)) {
        _error = 'That hasn\'t happened yet.';
      } else {
        _at = at;
        _error = null;
      }
    });
  }

  void _save() {
    void fail(String message) => setState(() => _error = message);
    final name = (_name?.text ?? '').trim().split(RegExp(r'\s+')).join(' ');
    if (name.isEmpty) return fail('Say what you did.');
    final minutesText = _minutes.text.trim();
    final minutes = minutesText.isEmpty ? null : double.tryParse(minutesText);
    if (minutesText.isNotEmpty && (minutes == null || minutes <= 0)) {
      return fail('Minutes is a number, like 30.');
    }
    final sets = <ExerciseSet>[];
    for (final (i, row) in _sets.indexed) {
      final repsText = row.reps.text.trim();
      final weightText = row.weight.text.trim();
      // A row left blank isn't a set.
      if (repsText.isEmpty && weightText.isEmpty) continue;
      final reps = int.tryParse(repsText);
      final weight = weightText.isEmpty ? null : double.tryParse(weightText);
      if (reps == null || reps < 1 || reps > 9999) {
        return fail('Set ${i + 1} needs its reps, like 8.');
      }
      if (weightText.isNotEmpty && (weight == null || weight < 0)) {
        return fail('The weight in set ${i + 1} is a number, like 135.');
      }
      sets.add(ExerciseSet(reps, weight));
    }
    final text = exerciseText(
      name,
      minutes: minutes,
      sets: sets,
      note: widget.editing?.note,
    );
    // A name with a word like `3x5` or `30min` in the wrong place would be
    // read back as sets or minutes.
    final read = parseExercise(text);
    if (read.name != name || read.sets.length != sets.length) {
      return fail('"$name" would read as sets or minutes. Name it in words.');
    }
    Navigator.pop(context, (text: text, at: _at));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final at = _at ?? widget.editing?.at;
    return AlertDialog(
      title: Text(widget.editing == null ? 'Log exercise' : 'Edit'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Autocomplete<ExerciseEntry>(
                initialValue: TextEditingValue(
                  text: widget.editing?.name ?? '',
                ),
                displayStringForOption: (known) => known.name,
                optionsBuilder: (value) {
                  final typed = value.text.trim().toLowerCase();
                  if (typed.isEmpty) return const [];
                  return widget.known
                      .where((k) => k.name.toLowerCase().contains(typed))
                      .take(6);
                },
                onSelected: _fill,
                fieldViewBuilder: (context, controller, focus, _) {
                  _name = controller;
                  return TextField(
                    controller: controller,
                    focusNode: focus,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Exercise',
                      hintText: 'Walk, Squat',
                    ),
                  );
                },
              ),
              TextField(
                controller: _minutes,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Minutes',
                  hintText: 'optional',
                  suffixText: 'min',
                ),
              ),
              for (final (i, row) in _sets.indexed)
                Row(
                  key: ObjectKey(row),
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 28,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          '${i + 1}',
                          style: theme.textTheme.bodyMedium!.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: row.reps,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'Reps'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: row.weight,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'Weight',
                          suffixText: widget.unit,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove set ${i + 1}',
                      iconSize: 18,
                      onPressed: () => setState(() {
                        _sets.removeAt(i).dispose();
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _addSet,
                icon: const Icon(Icons.add),
                label: const Text('Add a set'),
              ),
              const SizedBox(height: 4),
              WhenRow(at: at, now: widget.now, onPick: _pickTime),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    error,
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(widget.editing == null ? 'Log' : 'Save'),
        ),
      ],
    );
  }
}

/// An exercise log: today and this week, the minutes of each recent day,
/// and everything done a day at a time, newest first, with each
/// exercise's sets. Tap an entry to change it.
class ExerciseLogScreen extends ConsumerWidget {
  const ExerciseLogScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium!.copyWith(
      color: colors.onSurfaceVariant,
    );
    final stats = TrackerStats.of(tracker, now);
    final due = dueLine(tracker, now);
    final every = tracker.every;
    final unit = weightUnit(tracker);
    final bests = personalBests(tracker);
    // A row for each day's heading, then one for each thing done that day.
    final rows = <Object>[
      for (final day in exerciseDays(tracker)) ...[
        day,
        ...day.entries.reversed,
      ],
    ];

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall!.copyWith(color: colors.primary),
      ),
    );

    final summary = [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                tracker.kind.label,
                if (every != null) 'every ${spanLabel(every)}',
                if (stats.count > 0)
                  '${stats.count} logged since '
                      '${dayLabel(LocalDate.of(stats.first!.toLocal()), now, short: true)}',
              ].join('  ·  '),
              style: muted,
            ),
            for (final line in trackerLines(tracker, now))
              Text(line, style: muted),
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
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => logExercise(context, ref, tracker),
              icon: const Icon(Icons.add),
              label: const Text('Log exercise'),
            ),
          ],
        ),
      ),
      if (stats.count > 0) ...[
        heading('Last 30 days'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DailyBars(tracker: tracker, now: now, days: 30),
        ),
      ],
    ];

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go('/health')),
        title: Text(tracker.name),
        actions: trackerActions(context, ref, tracker),
      ),
      body: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: summary.length + rows.length,
            itemBuilder: (context, i) {
              if (i < summary.length) return summary[i];
              final row = rows[i - summary.length];
              if (row is! ExerciseEntry) {
                final day = row as ExerciseDay;
                final total = exerciseLabel(day.total, unit);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayLabel(day.day, now),
                        style: theme.textTheme.titleSmall!.copyWith(
                          color: colors.primary,
                        ),
                      ),
                      if (total.isNotEmpty)
                        Text(
                          total,
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                );
              }
              final name = row.name.isEmpty ? 'Exercise' : row.name;
              return ListTile(
                key: ValueKey('${row.at.toIso8601String()} ${row.entry.line}'),
                dense: true,
                title: Text(name),
                subtitle: Text(
                  [
                    clockLabel(row.at),
                    if (row.minutes case final minutes?)
                      '${formatAmount(minutes)} min',
                    if (row.sets.isNotEmpty) setsLabel(row.sets, unit),
                    if (bests.contains(row.entry)) 'new best',
                    ?row.note,
                  ].join('  ·  '),
                ),
                onTap: () => logExercise(context, ref, tracker, editing: row),
                trailing: IconButton(
                  tooltip: 'Remove $name',
                  iconSize: 18,
                  onPressed: () => ref
                      .read(taskStoreProvider.notifier)
                      .editTracker(
                        tracker.id,
                        (t) => t.withoutEntry(row.entry),
                      ),
                  icon: const Icon(Icons.close),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

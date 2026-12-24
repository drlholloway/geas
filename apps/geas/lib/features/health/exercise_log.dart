import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import '../../state/store.dart';
import 'log_screen.dart';

/// Asks what was done, how long it took and any sets, then logs it in
/// [tracker]. With [editing], changes that entry instead.
Future<void> logExercise(
  BuildContext context,
  WidgetRef ref,
  Tracker tracker, {
  ExerciseEntry? editing,
}) async {
  final saved = await showDialog<LoggedText>(
    context: context,
    builder: (context) => _ExerciseDialog(
      known: knownExercises(tracker),
      unit: weightUnit(tracker),
      editing: editing,
      now: ref.read(clockProvider)(),
    ),
  );
  saveLogged(ref, tracker, saved, editing: editing?.entry);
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
    final picked = await pickPastTime(
      context,
      now: widget.now,
      from: _at ?? widget.editing?.at.toLocal() ?? widget.now,
      helpText: 'When did you do it?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _at = picked.at ?? _at;
      _error = picked.error;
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
    return LogDialog(
      title: 'Log exercise',
      editing: widget.editing != null,
      at: _at ?? widget.editing?.at,
      now: widget.now,
      onPickTime: _pickTime,
      error: _error,
      onSave: _save,
      fields: [
        KnownField<ExerciseEntry>(
          label: 'Exercise',
          hint: 'Walk, Squat',
          initial: widget.editing?.name ?? '',
          known: widget.known,
          nameOf: (known) => known.name,
          onSelected: _fill,
          onController: (controller) => _name = controller,
        ),
        TextField(
          controller: _minutes,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
    final unit = weightUnit(tracker);
    final bests = personalBests(tracker);
    return LogScreen(
      tracker: tracker,
      logLabel: 'Log exercise',
      onLog: () => logExercise(context, ref, tracker),
      days: [
        for (final day in exerciseDays(tracker))
          (
            day: day.day,
            total: exerciseLabel(day.total, unit),
            flag: null,
            rows: [
              for (final entry in day.entries.reversed)
                (
                  entry: entry.entry,
                  title: entry.name.isEmpty ? 'Exercise' : entry.name,
                  details: [
                    if (entry.minutes case final minutes?)
                      '${formatAmount(minutes)} min',
                    if (entry.sets.isNotEmpty) setsLabel(entry.sets, unit),
                    if (bests.contains(entry.entry)) 'new best',
                    ?entry.note,
                  ],
                  onTap: () =>
                      logExercise(context, ref, tracker, editing: entry),
                ),
            ],
          ),
      ],
    );
  }
}

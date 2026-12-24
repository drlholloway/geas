import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import '../../state/store.dart';
import 'health_screen.dart' show kindIcon;

/// Asks what to track, starting on [kind], then adds it. Returns what was
/// added, or null if nothing was.
Future<Tracker?> addTracker(
  BuildContext context,
  WidgetRef ref, {
  TrackerKind kind = TrackerKind.med,
}) async {
  final created = await showDialog<Tracker>(
    context: context,
    builder: (context) => _TrackerDialog(
      kind: kind,
      onSave: (name, kind, every, unit, dose, target) => newTracker(
        name,
        ref.read(taskStoreProvider).trackers,
        kind: kind,
        every: every,
        unit: unit,
        dose: dose,
      ).copyWith(target: target),
    ),
  );
  if (created != null) {
    ref.read(taskStoreProvider.notifier).saveTracker(created);
  }
  return created;
}

/// Edits [tracker]'s name, kind and how often it's due.
Future<void> editTracker(
  BuildContext context,
  WidgetRef ref,
  Tracker tracker,
) async {
  final edited = await showDialog<Tracker>(
    context: context,
    builder: (context) => _TrackerDialog(
      tracker: tracker,
      onSave: (name, kind, every, unit, dose, target) {
        final others = ref
            .read(taskStoreProvider)
            .trackers
            .where((t) => t.id != tracker.id);
        if (others.any((t) => t.name.toLowerCase() == name.toLowerCase())) {
          throw FormatException('"$name" is already tracked.');
        }
        return tracker.copyWith(
          name: name,
          kind: kind,
          every: every,
          unit: unit,
          dose: dose,
          target: target,
        );
      },
    ),
  );
  if (edited == null) return;
  ref
      .read(taskStoreProvider.notifier)
      .editTracker(
        tracker.id,
        (t) => t.copyWith(
          name: edited.name,
          kind: edited.kind,
          every: edited.every,
          unit: edited.unit,
          dose: edited.dose,
          target: edited.target,
        ),
      );
}

class _TrackerDialog extends StatefulWidget {
  const _TrackerDialog({
    this.tracker,
    this.kind = TrackerKind.med,
    required this.onSave,
  });

  /// The tracker being edited, or null for a new one, which starts as
  /// [kind].
  final Tracker? tracker;
  final TrackerKind kind;

  /// Makes the tracker to save, throwing [FormatException] if it can't be.
  final Tracker Function(
    String name,
    TrackerKind kind,
    Duration? every,
    String? unit,
    double? dose,
    String? target,
  )
  onSave;

  @override
  State<_TrackerDialog> createState() => _TrackerDialogState();
}

class _TrackerDialogState extends State<_TrackerDialog> {
  late final _name = TextEditingController(text: widget.tracker?.name);
  late final _every = TextEditingController(
    text: switch (widget.tracker?.every) {
      null => '',
      final every => formatInterval(every),
    },
  );
  late final _unit = TextEditingController(text: widget.tracker?.unit);
  late final _dose = TextEditingController(
    text: switch (widget.tracker?.dose) {
      null => '',
      final dose => formatAmount(dose),
    },
  );
  late var _kind = widget.tracker?.kind ?? widget.kind;
  String? _nameError, _everyError, _doseError, _targetError;

  /// A food log's daily targets: calories, then grams of carbs, protein
  /// and fat.
  late final List<TextEditingController> _targets = () {
    final target = switch (widget.tracker) {
      final tracker? => foodTarget(tracker),
      null => Nutrition.none,
    };
    return [
      for (final value in [
        target.kcal,
        target.carbs,
        target.protein,
        target.fat,
      ])
        TextEditingController(text: value == null ? '' : formatAmount(value)),
    ];
  }();

  /// What an exercise log's weights are in.
  late var _weightUnit = switch (widget.tracker) {
    Tracker(kind: TrackerKind.exercise, unit: 'kg') => 'kg',
    _ => 'lb',
  };

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() => _nameError = null));
    _every.addListener(() => setState(() => _everyError = null));
    _dose.addListener(() => setState(() => _doseError = null));
    _unit.addListener(() => setState(() => _doseError = null));
  }

  @override
  void dispose() {
    _name.dispose();
    _every.dispose();
    _unit.dispose();
    _dose.dispose();
    for (final field in _targets) {
      field.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (_kind == TrackerKind.food) {
      final targets = <double?>[];
      for (final field in _targets) {
        final text = field.text.trim();
        final value = text.isEmpty ? null : double.tryParse(text);
        if (text.isNotEmpty && (value == null || value <= 0)) {
          setState(() => _targetError = 'Targets are numbers, like 2000.');
          return;
        }
        targets.add(value);
      }
      final target = targetText(
        Nutrition(
          kcal: targets[0],
          carbs: targets[1],
          protein: targets[2],
          fat: targets[3],
        ),
      );
      try {
        Navigator.pop(
          context,
          widget.onSave(name, _kind, null, null, null, target),
        );
      } on FormatException catch (e) {
        setState(() => _nameError = e.message);
      }
      return;
    }
    Duration? every;
    if (_every.text.trim().isNotEmpty) {
      try {
        every = parseInterval(_every.text);
      } on FormatException {
        setState(() => _everyError = 'Like 12h, 10d or 2w');
        return;
      }
    }
    if (_kind == TrackerKind.exercise) {
      try {
        Navigator.pop(
          context,
          widget.onSave(name, _kind, every, _weightUnit, null, null),
        );
      } on FormatException catch (e) {
        setState(() => _nameError = e.message);
      }
      return;
    }
    final unit = _unit.text.trim();
    final doseText = _dose.text.trim();
    final dose = double.tryParse(doseText);
    if (unit.contains(RegExp(r'\s'))) {
      setState(() => _doseError = 'The unit is one word, like mg');
      return;
    }
    if (doseText.isNotEmpty && (dose == null || dose <= 0 || unit.isEmpty)) {
      setState(
        () => _doseError = unit.isEmpty
            ? 'Give the unit too, like mg'
            : 'A number, like 500',
      );
      return;
    }
    try {
      Navigator.pop(
        context,
        widget.onSave(
          name,
          _kind,
          every,
          unit.isEmpty ? null : unit,
          dose,
          null,
        ),
      );
    } on FormatException catch (e) {
      setState(() => _nameError = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sensor = _kind == TrackerKind.sensor;
    final food = _kind == TrackerKind.food;
    final exercise = _kind == TrackerKind.exercise;
    // A log filled in by hand and one logged with a tap read their entries
    // differently, so one can't be edited into the other.
    final kinds = [
      for (final kind in TrackerKind.values)
        if (widget.tracker == null ||
            kind == widget.tracker!.kind ||
            (!kind.structured && !widget.tracker!.kind.structured))
          kind,
    ];
    return AlertDialog(
      title: Text(widget.tracker == null ? 'Track something' : 'Edit'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: sensor
                      ? 'CGM sensor'
                      : food
                      ? 'Food'
                      : exercise
                      ? 'Exercise'
                      : 'Metformin',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final kind in kinds)
                    ChoiceChip(
                      avatar: Icon(kindIcon(kind), size: 18),
                      showCheckmark: false,
                      label: Text(kind.label),
                      selected: kind == _kind,
                      onSelected: (_) => setState(() => _kind = kind),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                sensor
                    ? 'Replaced every several days. Shows how long each lasted.'
                    : food
                    ? 'What you eat, with its calories, carbs, protein and '
                          'fat. Shows each day\'s totals.'
                    : exercise
                    ? 'Activities and how long they took, and strength '
                          'exercises with their sets. Shows each day\'s totals.'
                    : 'Taken once or more a day. Shows how many a day.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (!food)
                TextField(
                  controller: _every,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: sensor
                        ? 'Replace every'
                        : exercise
                        ? 'Exercise every'
                        : 'Take every',
                    hintText: sensor
                        ? '10d; optional'
                        : exercise
                        ? '2d; optional'
                        : '12h; optional',
                    errorText: _everyError,
                  ),
                  onSubmitted: (_) => _save(),
                ),
              if (food) ...[
                const SizedBox(height: 16),
                Text(
                  'Daily targets, each optional',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final row in const [
                  [(0, 'Calories', 'kcal'), (1, 'Carbs', 'g')],
                  [(2, 'Protein', 'g'), (3, 'Fat', 'g')],
                ])
                  Row(
                    children: [
                      for (final (i, label, unit) in row) ...[
                        if (i.isOdd) const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _targets[i],
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (_targetError != null) {
                                setState(() => _targetError = null);
                              }
                            },
                            decoration: InputDecoration(
                              labelText: label,
                              suffixText: unit,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                if (_targetError case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      error,
                      style: Theme.of(context).textTheme.bodySmall!
                          .copyWith(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
              if (exercise) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(child: Text('Weights in')),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'lb', label: Text('lb')),
                        ButtonSegment(value: 'kg', label: Text('kg')),
                      ],
                      selected: {_weightUnit},
                      onSelectionChanged: (units) =>
                          setState(() => _weightUnit = units.single),
                    ),
                  ],
                ),
              ],
              if (!sensor && !food && !exercise)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _dose,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Usual dose',
                          hintText: '500; optional',
                          errorText: _doseError,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _unit,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Unit',
                          hintText: 'mg',
                        ),
                      ),
                    ),
                  ],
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
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: Text(widget.tracker == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

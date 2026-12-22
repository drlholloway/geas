import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';
import 'package:go_router/go_router.dart';

import '../../state/store.dart';
import '../tasks/due_label.dart';
import 'health_screen.dart';
import 'tracker_screen.dart';

String _clock(DateTime at) {
  final t = at.toLocal();
  return '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

/// Asks what was eaten and its numbers, then logs it in [tracker]. With
/// [editing], changes that entry instead.
Future<void> logFood(
  BuildContext context,
  WidgetRef ref,
  Tracker tracker, {
  FoodEntry? editing,
}) async {
  final saved = await showDialog<({String text, DateTime? at})>(
    context: context,
    builder: (context) => _FoodDialog(
      known: knownFoods(tracker),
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

class _FoodDialog extends StatefulWidget {
  const _FoodDialog({required this.known, required this.now, this.editing});

  /// What's been logged before, offered while typing.
  final List<FoodEntry> known;
  final DateTime now;

  /// The entry being changed, or null for a new one.
  final FoodEntry? editing;

  @override
  State<_FoodDialog> createState() => _FoodDialogState();
}

class _FoodDialogState extends State<_FoodDialog> {
  TextEditingController? _what;
  late final _kcal = _number(widget.editing?.nutrition.kcal);
  late final _carbs = _number(widget.editing?.nutrition.carbs);
  late final _protein = _number(widget.editing?.nutrition.protein);
  late final _fat = _number(widget.editing?.nutrition.fat);

  /// When it was eaten, if that's been set here.
  DateTime? _at;
  String? _error;

  static TextEditingController _number(double? value) =>
      TextEditingController(text: value == null ? '' : formatAmount(value));

  @override
  void dispose() {
    _kcal.dispose();
    _carbs.dispose();
    _protein.dispose();
    _fat.dispose();
    super.dispose();
  }

  void _fill(FoodEntry known) {
    String text(double? value) => value == null ? '' : formatAmount(value);
    _kcal.text = text(known.nutrition.kcal);
    _carbs.text = text(known.nutrition.carbs);
    _protein.text = text(known.nutrition.protein);
    _fat.text = text(known.nutrition.fat);
    setState(() => _error = null);
  }

  Future<void> _pickTime() async {
    final now = widget.now;
    final from = _at ?? widget.editing?.at.toLocal() ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      helpText: 'When did you eat it?',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(from),
    );
    if (time == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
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
    final numbers = <double?>[];
    for (final field in [_kcal, _carbs, _protein, _fat]) {
      final text = field.text.trim();
      final value = text.isEmpty ? null : double.tryParse(text);
      if (text.isNotEmpty && (value == null || value < 0)) {
        setState(() => _error = 'The numbers are plain numbers, like 250.');
        return;
      }
      numbers.add(value);
    }
    final nutrition = Nutrition(
      kcal: numbers[0],
      carbs: numbers[1],
      protein: numbers[2],
      fat: numbers[3],
    );
    final what = _what?.text.trim() ?? '';
    if (what.isEmpty && nutrition.isEmpty) {
      setState(() => _error = 'Say what you ate, or give a number.');
      return;
    }
    // A name that starts like a number (`2c of rice`) would be read back
    // as one, so it can't be the first word.
    if (parseFood(what).$2 != what.split(RegExp(r'\s+')).join(' ')) {
      setState(
        () => _error =
            'Start with a word: "${what.split(RegExp(r'\s+')).first}" '
            'reads as a number.',
      );
      return;
    }
    Navigator.pop(context, (text: foodText(what, nutrition), at: _at));
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    String unit,
  ) => Expanded(
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label, suffixText: unit),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final at = _at ?? widget.editing?.at;
    return AlertDialog(
      title: Text(widget.editing == null ? 'Log food' : 'Edit'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Autocomplete<FoodEntry>(
                initialValue: TextEditingValue(
                  text: widget.editing?.what ?? '',
                ),
                displayStringForOption: (known) => known.what,
                optionsBuilder: (value) {
                  final typed = value.text.trim().toLowerCase();
                  if (typed.isEmpty) return const [];
                  return widget.known
                      .where((k) => k.what.toLowerCase().contains(typed))
                      .take(6);
                },
                onSelected: _fill,
                fieldViewBuilder: (context, controller, focus, _) {
                  _what = controller;
                  return TextField(
                    controller: controller,
                    focusNode: focus,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'What',
                      hintText: 'Oatmeal with berries',
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _numberField(_kcal, 'Calories', 'kcal'),
                  const SizedBox(width: 12),
                  _numberField(_carbs, 'Carbs', 'g'),
                ],
              ),
              Row(
                children: [
                  _numberField(_protein, 'Protein', 'g'),
                  const SizedBox(width: 12),
                  _numberField(_fat, 'Fat', 'g'),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.schedule,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      at == null ? 'Now' : whenLabel(at, widget.now),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: _pickTime,
                    child: const Text('Another time'),
                  ),
                ],
              ),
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

/// A food log: today's totals, the calories of each recent day, and
/// everything eaten a day at a time, newest first. Tap an entry to change
/// it.
class FoodLogScreen extends ConsumerWidget {
  const FoodLogScreen({super.key, required this.tracker});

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
    final days = foodDays(tracker);
    // A row for each day's heading, then one for each thing eaten that day.
    final rows = <Object>[
      for (final day in days) ...[day, ...day.entries.reversed],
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
                if (stats.count > 0)
                  '${stats.count} logged since '
                      '${dayLabel(LocalDate.of(stats.first!.toLocal()), now, short: true)}',
              ].join('  ·  '),
              style: muted,
            ),
            for (final line in trackerLines(tracker, now))
              Text(line, style: muted),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => logFood(context, ref, tracker),
              icon: const Icon(Icons.add),
              label: const Text('Log food'),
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
              if (row is! FoodEntry) {
                final day = row as FoodDay;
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
                      if (!day.total.isEmpty)
                        Text(
                          day.total.label,
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                );
              }
              final name = row.what.isEmpty ? 'Something' : row.what;
              return ListTile(
                key: ValueKey('${row.at.toIso8601String()} ${row.entry.line}'),
                dense: true,
                title: Text(name),
                subtitle: Text(
                  [
                    _clock(row.at),
                    if (!row.nutrition.isEmpty) row.nutrition.label,
                  ].join('  ·  '),
                ),
                onTap: () => logFood(context, ref, tracker, editing: row),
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

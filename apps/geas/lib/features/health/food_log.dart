import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import '../../app/theme.dart';
import '../../state/store.dart';
import 'log_screen.dart';

/// Asks what was eaten and its numbers, then logs it in [tracker]. With
/// [editing], changes that entry instead.
Future<void> logFood(
  BuildContext context,
  WidgetRef ref,
  Tracker tracker, {
  FoodEntry? editing,
}) async {
  final saved = await showDialog<LoggedText>(
    context: context,
    builder: (context) => _FoodDialog(
      known: knownFoods(tracker),
      editing: editing,
      now: ref.read(clockProvider)(),
    ),
  );
  saveLogged(ref, tracker, saved, editing: editing?.entry);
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
    final picked = await pickPastTime(
      context,
      now: widget.now,
      from: _at ?? widget.editing?.at.toLocal() ?? widget.now,
      helpText: 'When did you eat it?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _at = picked.at ?? _at;
      _error = picked.error;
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
  Widget build(BuildContext context) => LogDialog(
    title: 'Log food',
    editing: widget.editing != null,
    at: _at ?? widget.editing?.at,
    now: widget.now,
    onPickTime: _pickTime,
    error: _error,
    onSave: _save,
    fields: [
      KnownField<FoodEntry>(
        label: 'What',
        hint: 'Oatmeal with berries',
        initial: widget.editing?.what ?? '',
        known: widget.known,
        nameOf: (known) => known.what,
        onSelected: _fill,
        onController: (controller) => _what = controller,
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
    ],
  );
}

/// A food log: today's totals, the calories of each recent day, and
/// everything eaten a day at a time, newest first. Tap an entry to change
/// it.
class FoodLogScreen extends ConsumerWidget {
  const FoodLogScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = foodTarget(tracker);
    final today = FoodStats.of(tracker, ref.watch(clockProvider)()).today;
    return LogScreen(
      tracker: tracker,
      logLabel: 'Log food',
      onLog: () => logFood(context, ref, tracker),
      progress: target.isEmpty
          ? null
          : TargetBars(eaten: today, target: target),
      days: [
        for (final day in foodDays(tracker))
          (
            day: day.day,
            total: day.total.against(target),
            flag: day.total.overLabel(target),
            rows: [
              for (final entry in day.entries.reversed)
                (
                  entry: entry.entry,
                  title: entry.what.isEmpty ? 'Something' : entry.what,
                  details: [
                    if (!entry.nutrition.isEmpty) entry.nutrition.label,
                  ],
                  onTap: () => logFood(context, ref, tracker, editing: entry),
                ),
            ],
          ),
      ],
    );
  }
}

/// Today against a food log's daily targets: a bar for each number that
/// has one, with how much is left or how far over.
class TargetBars extends StatelessWidget {
  const TargetBars({super.key, required this.eaten, required this.target});

  final Nutrition eaten, target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Calories, carbs and fat are flagged once past their target; more
    // protein than planned isn't a problem.
    final warning = warningColor(theme.colorScheme);
    final over = eaten.over(target);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        children: [
          for (final (name, unit, value, goal, flagged) in [
            (
              'Calories',
              'kcal',
              eaten.kcal,
              target.kcal,
              over.contains('calories'),
            ),
            ('Carbs', 'g', eaten.carbs, target.carbs, over.contains('carbs')),
            ('Protein', 'g', eaten.protein, target.protein, false),
            ('Fat', 'g', eaten.fat, target.fat, over.contains('fat')),
          ])
            if (goal != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(name, style: theme.textTheme.bodyMedium),
                        ),
                        Text(
                          _progress(value ?? 0, goal, unit),
                          style: flagged
                              ? muted.copyWith(
                                  color: warning,
                                  fontWeight: FontWeight.w600,
                                )
                              : muted,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: ((value ?? 0) / goal).clamp(0, 1).toDouble(),
                      minHeight: 6,
                      color: flagged ? warning : null,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  /// `770 of 2000 kcal  ·  1230 left`, or `over` past the target.
  static String _progress(double value, double goal, String unit) {
    final left = goal.round() - value.round();
    return '${value.round()} of ${goal.round()} $unit  ·  '
        '${left >= 0 ? '$left left' : '${-left} over'}';
  }
}

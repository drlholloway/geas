import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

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
  Widget build(BuildContext context, WidgetRef ref) => LogScreen(
    tracker: tracker,
    logLabel: 'Log food',
    onLog: () => logFood(context, ref, tracker),
    days: [
      for (final day in foodDays(tracker))
        (
          day: day.day,
          total: day.total.label,
          rows: [
            for (final entry in day.entries.reversed)
              (
                entry: entry.entry,
                title: entry.what.isEmpty ? 'Something' : entry.what,
                details: [if (!entry.nutrition.isEmpty) entry.nutrition.label],
                onTap: () => logFood(context, ref, tracker, editing: entry),
              ),
          ],
        ),
    ],
  );
}

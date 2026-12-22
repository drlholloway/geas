import 'local_date.dart';
import 'tracker.dart';

final _measure =
    RegExp(r'^(\d+(?:\.\d+)?)(kcal|cal|c|p|f)$', caseSensitive: false);
final _space = RegExp(r'\s+');

/// The energy and macronutrients of something eaten, or of a day: calories
/// (kcal) and grams of carbohydrate, protein and fat. Any may be unknown.
class Nutrition {
  const Nutrition({this.kcal, this.carbs, this.protein, this.fat});

  static const none = Nutrition();

  final double? kcal, carbs, protein, fat;

  /// Whether none of the four is known.
  bool get isEmpty =>
      kcal == null && carbs == null && protein == null && fat == null;

  Nutrition operator +(Nutrition other) => Nutrition(
        kcal: _sum(kcal, other.kcal),
        carbs: _sum(carbs, other.carbs),
        protein: _sum(protein, other.protein),
        fat: _sum(fat, other.fat),
      );

  /// Each number divided by [by], for an average.
  Nutrition operator /(num by) => Nutrition(
        kcal: kcal == null ? null : kcal! / by,
        carbs: carbs == null ? null : carbs! / by,
        protein: protein == null ? null : protein! / by,
        fat: fat == null ? null : fat! / by,
      );

  /// As the first words of an entry: `520kcal 45c 30p 20f`.
  String get text => [
        if (kcal != null) '${formatAmount(kcal!)}kcal',
        if (carbs != null) '${formatAmount(carbs!)}c',
        if (protein != null) '${formatAmount(protein!)}p',
        if (fat != null) '${formatAmount(fat!)}f',
      ].join(' ');

  /// In words, to the whole number: `520 kcal · 45 g carbs · 30 g protein
  /// · 20 g fat`. Empty if nothing is known.
  String get label => [
        if (kcal != null) '${kcal!.round()} kcal',
        if (carbs != null) '${carbs!.round()} g carbs',
        if (protein != null) '${protein!.round()} g protein',
        if (fat != null) '${fat!.round()} g fat',
      ].join(' · ');

  /// In words against a day's [target], for each number either has:
  /// `770 of 2000 kcal · 72 of 250 g carbs · 49 g protein`.
  String against(Nutrition target) {
    String? part(double? value, double? goal, String unit) => switch (goal) {
          null => value == null ? null : '${value.round()} $unit',
          _ => '${(value ?? 0).round()} of ${goal.round()} $unit',
        };
    return [
      part(kcal, target.kcal, 'kcal'),
      part(carbs, target.carbs, 'g carbs'),
      part(protein, target.protein, 'g protein'),
      part(fat, target.fat, 'g fat'),
    ].nonNulls.join(' · ');
  }

  /// Which of these numbers are past [target], among the ones generally
  /// worth staying under: `calories`, `carbs` and `fat`. Going past a
  /// protein target isn't a problem, so it's never listed. Compared as
  /// shown, to the whole number.
  List<String> over(Nutrition target) {
    bool past(double? value, double? goal) =>
        goal != null && (value ?? 0).round() > goal.round();
    return [
      if (past(kcal, target.kcal)) 'calories',
      if (past(carbs, target.carbs)) 'carbs',
      if (past(fat, target.fat)) 'fat',
    ];
  }

  /// [over] in words: `Over on calories and carbs`, or null if none is.
  String? overLabel(Nutrition target) => switch (over(target)) {
        [] => null,
        [final one] => 'Over on $one',
        [...final most, final last] => 'Over on ${most.join(', ')} and $last',
      };

  @override
  bool operator ==(Object other) =>
      other is Nutrition &&
      other.kcal == kcal &&
      other.carbs == carbs &&
      other.protein == protein &&
      other.fat == fat;

  @override
  int get hashCode => Object.hash(kcal, carbs, protein, fat);

  @override
  String toString() => 'Nutrition($text)';
}

double? _sum(double? a, double? b) =>
    a == null && b == null ? null : (a ?? 0) + (b ?? 0);

/// One entry of a food log: a body line such as
/// `- 2026-12-22T08:02:11-06:00 520kcal 45c 30p 20f Oatmeal with berries`.
///
/// The numbers are the first words, in any order and each optional: `kcal`
/// (or `cal`) for calories, and `c`, `p` and `f` for grams of carbs, protein
/// and fat. The rest is what was eaten.
class FoodEntry {
  const FoodEntry(this.entry, this.what, this.nutrition);

  /// Reads [entry]'s text.
  factory FoodEntry.of(TrackerEntry entry) {
    final (nutrition, what) = parseFood(entry.note ?? '');
    return FoodEntry(entry, what, nutrition);
  }

  /// The line in the tracker, with its time.
  final TrackerEntry entry;

  /// What was eaten; empty if only numbers were written.
  final String what;
  final Nutrition nutrition;

  DateTime get at => entry.at;
}

/// Splits the text of a food entry into its numbers and what was eaten.
(Nutrition, String) parseFood(String text) {
  final words = text.trim().split(_space)..removeWhere((w) => w.isEmpty);
  final found = <String, double>{};
  var i = 0;
  for (; i < words.length; i++) {
    final m = _measure.firstMatch(words[i]);
    if (m == null) break;
    final key = switch (m[2]!.toLowerCase()) { 'cal' => 'kcal', final k => k };
    // A second `c` is part of what was eaten, not a number to add.
    if (found.containsKey(key)) break;
    found[key] = double.parse(m[1]!);
  }
  return (
    Nutrition(
      kcal: found['kcal'],
      carbs: found['c'],
      protein: found['p'],
      fat: found['f'],
    ),
    words.skip(i).join(' '),
  );
}

/// The text of a food entry, as [parseFood] reads it.
String foodText(String what, Nutrition nutrition) => [
      if (!nutrition.isEmpty) nutrition.text,
      ...what.trim().split(_space).where((w) => w.isNotEmpty),
    ].join(' ');

/// The daily targets of the food log [tracker]: its `target` key, written
/// like an entry's numbers (`2000kcal 250c 120p 70f`). A bare number is
/// calories. Empty if it has none; a target of zero isn't one.
Nutrition foodTarget(Tracker tracker) {
  final text = tracker.target?.trim() ?? '';
  final bare = double.tryParse(text);
  final read = bare != null ? Nutrition(kcal: bare) : parseFood(text).$1;
  double? positive(double? value) => value == null || value <= 0 ? null : value;
  return Nutrition(
    kcal: positive(read.kcal),
    carbs: positive(read.carbs),
    protein: positive(read.protein),
    fat: positive(read.fat),
  );
}

/// [target] as the `target` key holds it, or null for none.
String? targetText(Nutrition target) => target.isEmpty ? null : target.text;

/// Every entry of the food log [tracker], oldest first.
List<FoodEntry> foodEntries(Tracker tracker) =>
    [for (final entry in tracker.entries) FoodEntry.of(entry)];

/// What was eaten on one day.
typedef FoodDay = ({LocalDate day, List<FoodEntry> entries, Nutrition total});

/// The food log [tracker] a day at a time, newest day first, each day's
/// entries in time order. Days are the device's.
List<FoodDay> foodDays(Tracker tracker) {
  final days = <LocalDate, List<FoodEntry>>{};
  for (final entry in foodEntries(tracker)) {
    (days[LocalDate.of(entry.at.toLocal())] ??= []).add(entry);
  }
  return [
    for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a)))
      (
        day: day,
        entries: days[day]!,
        total: days[day]!.fold(Nutrition.none, (sum, e) => sum + e.nutrition),
      ),
  ];
}

/// The total eaten on each of the [days] days ending today, oldest first.
List<Nutrition> dailyNutrition(Tracker tracker, DateTime now, {int days = 14}) {
  final today = LocalDate.of(now.toLocal());
  final totals = List.filled(days, Nutrition.none);
  for (final entry in foodEntries(tracker)) {
    final age = _daysBetween(LocalDate.of(entry.at.toLocal()), today);
    if (age >= 0 && age < days) {
      totals[days - 1 - age] += entry.nutrition;
    }
  }
  return totals;
}

/// A food log's totals, as of a moment.
class FoodStats {
  const FoodStats._(this.today, this.weekAverage, this.weekDays);

  factory FoodStats.of(Tracker tracker, DateTime now) {
    final today = LocalDate.of(now.toLocal());
    final week = [
      for (final d in foodDays(tracker))
        if (_daysBetween(d.day, today) case >= 0 && < 7) d,
    ];
    final total = week.fold(Nutrition.none, (sum, d) => sum + d.total);
    return FoodStats._(
      week.where((d) => d.day == today).firstOrNull?.total ?? Nutrition.none,
      week.isEmpty || total.isEmpty ? null : total / week.length,
      week.length,
    );
  }

  /// The total logged today.
  final Nutrition today;

  /// The average over the days with anything logged among the 7 ending
  /// today; a day with nothing logged was most likely not written down, so
  /// it doesn't count as a day of eating nothing. Null with no numbers.
  final Nutrition? weekAverage;

  /// How many of those 7 days have anything logged.
  final int weekDays;
}

/// The different things logged in [tracker], most recent first, each as it
/// was last logged: for offering what's been eaten before, with its
/// numbers. Names differing only in case are the same thing.
List<FoodEntry> knownFoods(Tracker tracker) {
  final seen = <String>{};
  return [
    for (final entry in foodEntries(tracker).reversed)
      if (entry.what.isNotEmpty && seen.add(entry.what.toLowerCase())) entry,
  ];
}

int _daysBetween(LocalDate a, LocalDate b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

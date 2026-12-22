import 'package:geas_core/geas_core.dart';
import 'package:test/test.dart';

/// A local time on November [day], 2026.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 11, day, hour, minute);

void main() {
  final food = newTracker('Food', const [], kind: TrackerKind.food);

  Tracker eaten(Tracker log, DateTime at, String what,
          [Nutrition nutrition = Nutrition.none]) =>
      log.log(at, note: foodText(what, nutrition));

  group('entries', () {
    test('numbers are the first words, in any order, each optional', () {
      expect(
        parseFood('520kcal 45c 30p 20f Oatmeal with berries'),
        (
          const Nutrition(kcal: 520, carbs: 45, protein: 30, fat: 20),
          'Oatmeal with berries',
        ),
      );
      expect(parseFood('12.5P 300CAL eggs'),
          (const Nutrition(kcal: 300, protein: 12.5), 'eggs'));
      expect(parseFood('Coffee'), (Nutrition.none, 'Coffee'));
      expect(parseFood('95kcal'), (const Nutrition(kcal: 95), ''));
      expect(parseFood(''), (Nutrition.none, ''));
    });

    test('only leading words count, and each number once', () {
      expect(parseFood('toast 2c jam'), (Nutrition.none, 'toast 2c jam'));
      expect(
          parseFood('30c 2c flour'), (const Nutrition(carbs: 30), '2c flour'));
    });

    test('written text reads back the same', () {
      const n = Nutrition(kcal: 410.5, carbs: 52, fat: 9);
      expect(foodText('  Burrito   bowl ', n), '410.5kcal 52c 9f Burrito bowl');
      expect(parseFood(foodText('Burrito bowl', n)), (n, 'Burrito bowl'));
      expect(foodText('Tea', Nutrition.none), 'Tea');
    });

    test('a food log is a tracker file, an entry a line', () {
      final log = eaten(food, _at(9, 8, 5), 'Oatmeal',
          const Nutrition(kcal: 300, carbs: 54, protein: 10, fat: 5));
      expect(
          log.encode(), startsWith('---\nid: food\nname: Food\nkind: food\n'));
      expect(
          log.body,
          matches(r'^- 2026-11-09T08:05:00[+-]\d\d:\d\d '
              r'300kcal 54c 10p 5f Oatmeal\n$'));
      final read = foodEntries(Tracker.parse(log.encode())).single;
      expect(read.what, 'Oatmeal');
      expect(read.nutrition.carbs, 54);
      expect(read.at.toLocal(), _at(9, 8, 5));
    });

    test('a unit left in the file is not read as an amount', () {
      final log = Tracker.parse('---\nid: food\nname: Food\nkind: food\n'
          'unit: c\ndose: 5\n---\n- 2026-11-09T08:05:00Z 30c Toast\n');
      expect(log.entries.single.amount, isNull);
      expect(foodEntries(log).single.nutrition, const Nutrition(carbs: 30));
      expect(log.log(_at(9, 9), note: 'Tea').body, endsWith(' Tea\n'));
      expect(TrackerStats.of(log, _at(9, 12)).amountToday, isNull);
    });
  });

  group('totals', () {
    var log = food;
    log =
        eaten(log, _at(7, 19), 'Pizza', const Nutrition(kcal: 900, carbs: 100));
    log = eaten(log, _at(9, 12, 30), 'Salad',
        const Nutrition(kcal: 350, carbs: 20, protein: 25, fat: 18));
    log = eaten(log, _at(9, 8), 'Oatmeal',
        const Nutrition(kcal: 300, carbs: 54, protein: 10, fat: 5));
    log = eaten(log, _at(9, 15), 'Coffee');
    log = eaten(log, _at(1, 8), 'oatmeal', const Nutrition(kcal: 280));
    final now = _at(9, 18);

    test('days, newest first, each in time order with its total', () {
      final days = foodDays(log);
      expect(days.map((d) => '${d.day}'),
          ['2026-11-09', '2026-11-07', '2026-11-01']);
      expect(days.first.entries.map((e) => e.what),
          ['Oatmeal', 'Salad', 'Coffee']);
      expect(days.first.total,
          const Nutrition(kcal: 650, carbs: 74, protein: 35, fat: 23));
      expect(days.first.total.label,
          '650 kcal · 74 g carbs · 35 g protein · 23 g fat');
      expect(days[1].total, const Nutrition(kcal: 900, carbs: 100));
    });

    test('a total per day', () {
      final totals = dailyNutrition(log, now, days: 3);
      expect(totals.map((n) => n.kcal), [900, null, 650]);
    });

    test('the week averages over the days logged', () {
      final stats = FoodStats.of(log, now);
      expect(stats.today.kcal, 650);
      expect(stats.weekDays, 2);
      expect(stats.weekAverage!.kcal, 775);
      expect(stats.weekAverage!.carbs, 87);
      expect(stats.weekAverage!.protein, 17.5);
      expect(FoodStats.of(food, now).weekAverage, isNull);
      expect(FoodStats.of(food, now).today.isEmpty, isTrue);
    });

    test('what has been eaten before, as it was last logged', () {
      final known = knownFoods(log);
      expect(known.map((e) => e.what), ['Coffee', 'Salad', 'Oatmeal', 'Pizza']);
      expect(known[2].nutrition.kcal, 300);
    });
  });

  group('daily targets', () {
    test('are written like an entry\'s numbers, and round-trip', () {
      const target = Nutrition(kcal: 2000, carbs: 250, protein: 120);
      final log = food.copyWith(target: targetText(target));
      expect(log.encode(), contains('\ntarget: 2000kcal 250c 120p\n'));
      final read = Tracker.parse(log.encode());
      expect(read, log);
      expect(foodTarget(read), target);
      final cleared = Tracker.parse(read.copyWith(target: null).encode());
      expect(cleared.target, isNull);
      expect(foodTarget(cleared).isEmpty, isTrue);
      expect(targetText(Nutrition.none), isNull);
      expect(foodTarget(food).isEmpty, isTrue);
    });

    test('a bare number is calories, and zero or junk is no target', () {
      Nutrition of(String yaml) => foodTarget(Tracker.parse(
          '---\nid: food\nname: Food\nkind: food\ntarget: $yaml\n---\n'));
      expect(of('1800'), const Nutrition(kcal: 1800));
      expect(of('1800cal 0c 60f'), const Nutrition(kcal: 1800, fat: 60));
      expect(of('plenty').isEmpty, isTrue);
    });

    test('going over calories, carbs or fat is flagged; protein is not', () {
      const target = Nutrition(kcal: 2000, carbs: 250, protein: 120, fat: 70);
      const day = Nutrition(kcal: 2100, carbs: 250.4, protein: 150, fat: 71);
      expect(day.over(target), ['calories', 'fat']);
      expect(day.overLabel(target), 'Over on calories and fat');
      expect(
        const Nutrition(kcal: 2001, carbs: 300, fat: 90).overLabel(target),
        'Over on calories, carbs and fat',
      );
      expect(const Nutrition(carbs: 251).overLabel(target), 'Over on carbs');
      expect(const Nutrition(protein: 500).overLabel(target), isNull);
      expect(day.overLabel(Nutrition.none), isNull);
    });

    test('a day reads against them', () {
      const target = Nutrition(kcal: 2000, protein: 120);
      expect(
        const Nutrition(kcal: 770.4, carbs: 72).against(target),
        '770 of 2000 kcal · 72 g carbs · 0 of 120 g protein',
      );
      expect(const Nutrition(kcal: 5).against(Nutrition.none), '5 kcal');
      expect(Nutrition.none.against(Nutrition.none), '');
    });
  });
}

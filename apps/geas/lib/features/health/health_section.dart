import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

/// The parts of Health, a tab each: medications and sensors together, then
/// the food logs, then the exercise logs.
enum HealthSection {
  meds(
    'Meds',
    TrackerKind.med,
    'No medications or sensors yet.\nAdd one to log each time you take or '
        'replace it.',
    'Track something',
  ),
  food(
    'Food',
    TrackerKind.food,
    'No food log yet.\nAdd one to log what you eat, with its calories, '
        'carbs, protein and fat.',
    'Add a food log',
  ),
  exercise(
    'Exercise',
    TrackerKind.exercise,
    'No exercise log yet.\nAdd one to log activities, minutes and sets.',
    'Add an exercise log',
  );

  const HealthSection(this.label, this.adds, this.empty, this.addLabel);

  /// The name on its tab.
  final String label;

  /// The kind its add button starts on.
  final TrackerKind adds;

  /// What it says with nothing in it, and the button under that.
  final String empty;
  final String addLabel;

  /// The section a tracker of [kind] is in.
  static HealthSection of(TrackerKind kind) => switch (kind) {
    TrackerKind.med || TrackerKind.sensor => meds,
    TrackerKind.food => food,
    TrackerKind.exercise => exercise,
  };

  /// The section to open on: the first with something in it, else [meds].
  static HealthSection first(Iterable<Tracker> trackers) {
    final used = {for (final t in trackers) of(t.kind)};
    return values.firstWhere(used.contains, orElse: () => meds);
  }
}

/// The section of Health last chosen, so coming back from a tracker's
/// screen returns to its tab; null until one is chosen.
class HealthSectionNotifier extends Notifier<HealthSection?> {
  @override
  HealthSection? build() => null;

  void show(HealthSection section) => state = section;
}

final healthSectionProvider =
    NotifierProvider<HealthSectionNotifier, HealthSection?>(
      HealthSectionNotifier.new,
    );

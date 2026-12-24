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

/// One thing logged, as a food or exercise log's screen lists it.
typedef LogRow = ({
  TrackerEntry entry,
  String title,

  /// What follows the time under the title.
  List<String> details,
  VoidCallback onTap,
});

/// A day of a log: its total in words, anything about it to call out
/// (`Over on carbs`), and what was logged, latest first.
typedef LogDay = ({
  LocalDate day,
  String total,
  String? flag,
  List<LogRow> rows,
});

/// The screen of a log that's filled in by hand (food, exercise): its
/// summary, a bar for each recent day, and everything logged a day at a
/// time, newest first. Tap an entry to change it.
class LogScreen extends ConsumerWidget {
  const LogScreen({
    super.key,
    required this.tracker,
    required this.logLabel,
    required this.onLog,
    required this.days,
    this.progress,
  });

  final Tracker tracker;

  /// Shown under the summary, such as today against a food log's targets.
  final Widget? progress;

  /// The button that logs something new, and what it does.
  final String logLabel;
  final VoidCallback onLog;
  final List<LogDay> days;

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
    // A row for each day's heading, then one for each thing logged that day.
    final rows = <Object>[
      for (final day in days) ...[day, ...day.rows],
    ];
    final title = theme.textTheme.titleSmall!.copyWith(color: colors.primary);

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
            if (progress != null) ...[const SizedBox(height: 12), progress!],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onLog,
              icon: const Icon(Icons.add),
              label: Text(logLabel),
            ),
          ],
        ),
      ),
      if (stats.count > 0) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text('Last 30 days', style: title),
        ),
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
              if (row is LogDay) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dayLabel(row.day, now), style: title),
                      if (row.total.isNotEmpty)
                        Text(
                          row.total,
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (row.flag case final flag?)
                        Text(
                          flag,
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: warningColor(colors),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                );
              }
              final (:entry, title: name, :details, :onTap) = row as LogRow;
              return ListTile(
                key: ValueKey('${entry.at.toIso8601String()} ${entry.line}'),
                dense: true,
                title: Text(name),
                subtitle: Text(
                  [clockLabel(entry.at), ...details].join('  ·  '),
                ),
                onTap: onTap,
                trailing: IconButton(
                  tooltip: 'Remove $name',
                  iconSize: 18,
                  onPressed: () => ref
                      .read(taskStoreProvider.notifier)
                      .editTracker(tracker.id, (t) => t.withoutEntry(entry)),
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

/// What a log dialog hands back: the entry's text, and when, if that was
/// set there.
typedef LoggedText = ({String text, DateTime? at});

/// Writes what a log dialog [saved] to [tracker]: a new entry, or in place
/// of [editing], which keeps its time unless another was picked.
void saveLogged(
  WidgetRef ref,
  Tracker tracker,
  LoggedText? saved, {
  TrackerEntry? editing,
}) {
  if (saved == null) return;
  final at = saved.at ?? editing?.at ?? ref.read(clockProvider)();
  ref
      .read(taskStoreProvider.notifier)
      .editTracker(
        tracker.id,
        (t) => (editing == null ? t : t.withoutEntry(editing)).log(
          at,
          note: saved.text,
        ),
      );
}

/// The frame of a dialog that logs or edits one entry: its [fields], then
/// when it happened, any [error], and Cancel and Log (or Save) buttons.
class LogDialog extends StatelessWidget {
  const LogDialog({
    super.key,
    required this.title,
    required this.editing,
    required this.fields,
    required this.at,
    required this.now,
    required this.onPickTime,
    required this.error,
    required this.onSave,
  });

  /// The title for a new entry; one being changed says Edit.
  final String title;
  final bool editing;
  final List<Widget> fields;
  final DateTime? at;
  final DateTime now;
  final VoidCallback onPickTime;
  final String? error;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(editing ? 'Edit' : title),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...fields,
              const SizedBox(height: 12),
              WhenRow(at: at, now: now, onPick: onPickTime),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    error!,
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
        FilledButton(onPressed: onSave, child: Text(editing ? 'Save' : 'Log')),
      ],
    );
  }
}

/// The field of a log dialog that names what was eaten or done, offering
/// the [known] ones whose name contains what's typed.
class KnownField<T extends Object> extends StatelessWidget {
  const KnownField({
    super.key,
    required this.label,
    required this.hint,
    required this.initial,
    required this.known,
    required this.nameOf,
    required this.onSelected,
    required this.onController,
  });

  final String label, hint, initial;
  final List<T> known;
  final String Function(T known) nameOf;

  /// One of the [known] was picked, to fill the other fields from.
  final ValueChanged<T> onSelected;

  /// Hands over the field's controller, to read what was typed.
  final ValueChanged<TextEditingController> onController;

  @override
  Widget build(BuildContext context) => Autocomplete<T>(
    initialValue: TextEditingValue(text: initial),
    displayStringForOption: nameOf,
    optionsBuilder: (value) {
      final typed = value.text.trim().toLowerCase();
      if (typed.isEmpty) return const [];
      return known
          .where((k) => nameOf(k).toLowerCase().contains(typed))
          .take(6);
    },
    onSelected: onSelected,
    fieldViewBuilder: (context, controller, focus, _) {
      onController(controller);
      return TextField(
        controller: controller,
        focusNode: focus,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(labelText: label, hintText: hint),
      );
    },
  );
}

/// Asks when something happened, up to [now]. Null if dismissed; else the
/// time, or why it can't be that.
Future<({DateTime? at, String? error})?> pickPastTime(
  BuildContext context, {
  required DateTime now,
  required DateTime from,
  required String helpText,
}) async {
  final at = await pickLogTime(
    context,
    now: now,
    from: from,
    helpText: helpText,
  );
  if (at == null) return null;
  return at.isAfter(now)
      ? (at: null, error: 'That hasn\'t happened yet.')
      : (at: at, error: null);
}

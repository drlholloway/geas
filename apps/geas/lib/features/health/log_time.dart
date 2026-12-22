import 'package:material_ui/material_ui.dart';

import 'health_screen.dart' show whenLabel;

/// "08:05" for [at], here.
String clockLabel(DateTime at) {
  final t = at.toLocal();
  return '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

/// Asks for a day and a time, starting from [from]. Null if either was
/// dismissed. The time may be after [now]; the caller says so.
Future<DateTime?> pickLogTime(
  BuildContext context, {
  required DateTime now,
  required DateTime from,
  required String helpText,
}) async {
  final day = await showDatePicker(
    context: context,
    initialDate: from,
    firstDate: DateTime(now.year - 5),
    lastDate: now,
    helpText: helpText,
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(from),
  );
  if (time == null) return null;
  return DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

/// The row of a log dialog that says when: [at], or "Now" for null, with a
/// button to pick another time.
class WhenRow extends StatelessWidget {
  const WhenRow({
    super.key,
    required this.at,
    required this.now,
    required this.onPick,
  });

  final DateTime? at;
  final DateTime now;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Icons.schedule,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            at == null ? 'Now' : whenLabel(at!, now),
            style: theme.textTheme.bodyMedium,
          ),
        ),
        TextButton(onPressed: onPick, child: const Text('Another time')),
      ],
    );
  }
}

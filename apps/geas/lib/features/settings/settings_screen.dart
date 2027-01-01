import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';
import 'package:go_router/go_router.dart';

import '../../state/conflicts.dart';
import '../../state/environment.dart';
import '../../state/session.dart';
import '../../state/store.dart';
import '../../state/sync.dart';
import '../../state/updates.dart';
import '../shell/sidebar.dart';
import '../shell/sync_status.dart';
import '../tasks/due_label.dart';

/// Where help lives, and the tip jar.
const helpUrl = 'https://github.com/drlholloway/geas/wiki';
const tipUrl = 'https://buymeacoffee.com/drlholloway';
const sourceUrl = 'https://github.com/drlholloway/geas';

/// The data repo, this device, the token and sync, with ways to replace
/// the token or disconnect; then help and about.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(configProvider).value;
    final status = ref.watch(syncProvider);
    final conflicts = ref.watch(conflictsProvider).value?.length ?? 0;
    final now = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < sidebarBreakpoint;
    if (config == null) return const Scaffold();

    final env = ref.read(environmentProvider);
    final update = ref.watch(updateProvider);
    final local = config.repo.isLocal;
    final expires = config.tokenExpires;
    final warning = tokenExpiryWarning(config, now);
    final syncLine = switch (status) {
      SyncStatus(syncing: true) => 'Syncing…',
      SyncStatus(error: final error?) => error,
      SyncStatus(lastSynced: final then?) => 'Synced ${syncedAgo(then, now)}',
      _ => 'Not synced yet',
    };

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge!.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      drawer: narrow ? const Drawer(child: Sidebar()) : null,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (local) ...[
            heading('Data'),
            ListTile(
              leading: const Icon(Icons.smartphone),
              title: const Text('On this device only'),
              subtitle: const Text(
                'Nothing syncs. Connect a repo to keep a copy there and '
                'share it with your other devices; what\'s here goes with '
                'it.',
              ),
              trailing: FilledButton.tonal(
                onPressed: () => context.push('/settings/connect'),
                child: const Text('Connect'),
              ),
            ),
          ] else ...[
            heading('Sync'),
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Data repo'),
              subtitle: Text('${config.repo}'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => env.openUrl(config.repo.web),
            ),
            ListTile(
              leading: const Icon(Icons.devices_outlined),
              title: const Text('This device'),
              subtitle: Text(config.device),
            ),
            ListTile(
              leading: Icon(
                status.error == null
                    ? Icons.cloud_done_outlined
                    : Icons.sync_problem,
              ),
              title: const Text('Last sync'),
              subtitle: Text(syncLine),
              trailing: TextButton(
                onPressed: status.syncing
                    ? null
                    : () => ref.read(syncProvider.notifier).sync(),
                child: const Text('Sync now'),
              ),
            ),
            if (conflicts > 0)
              ListTile(
                leading: Icon(Icons.merge_type, color: theme.colorScheme.error),
                title: const Text('Conflicts'),
                subtitle: Text(
                  'Sync kept one side of $conflicts '
                  '${conflicts == 1 ? 'conflict' : 'conflicts'}.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/conflicts'),
              ),
            SwitchListTile(
              secondary: const Icon(Icons.autorenew),
              title: const Text('Sync on its own'),
              subtitle: Text(
                env.backgroundScheduler?.where ?? 'While Geas is open.',
              ),
              value: config.backgroundSync,
              onChanged: (on) => ref
                  .read(configProvider.notifier)
                  .save(config.copyWith(backgroundSync: on)),
            ),
            if (config.backgroundSync)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('How often'),
                trailing: DropdownButton<int>(
                  value: config.syncMinutes,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final minutes in {
                      ...syncMinuteChoices,
                      config.syncMinutes,
                    }.toList()..sort())
                      DropdownMenuItem(
                        value: minutes,
                        child: Text(_everyLabel(minutes)),
                      ),
                  ],
                  onChanged: (minutes) => ref
                      .read(configProvider.notifier)
                      .save(config.copyWith(syncMinutes: minutes)),
                ),
              ),
          ],
          if (env.reminders != null) ...[
            heading('Reminders'),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_outlined),
              title: const Text('Remind me'),
              subtitle: const Text(
                'A notification when a task is due, and when a medication '
                'or sensor is due again. Set for this device only. Tapping '
                'one dismisses it on your other devices too.',
              ),
              value: config.reminders,
              onChanged: (on) async {
                final messenger = ScaffoldMessenger.of(context);
                if (on && !await env.reminders!.requestPermission()) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Notifications are turned off for Geas. Allow them '
                        'in the system settings, then try again.',
                      ),
                    ),
                  );
                  return;
                }
                await ref
                    .read(configProvider.notifier)
                    .save(config.copyWith(reminders: on));
              },
            ),
            if (config.reminders)
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Tasks with no time'),
                subtitle: const Text('When to remind you on the day.'),
                trailing: TextButton(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: config.reminderMinutes ~/ 60,
                        minute: config.reminderMinutes % 60,
                      ),
                    );
                    if (picked == null) return;
                    await ref
                        .read(configProvider.notifier)
                        .save(
                          config.copyWith(
                            reminderMinutes: picked.hour * 60 + picked.minute,
                          ),
                        );
                  },
                  child: Text(
                    '${(config.reminderMinutes ~/ 60).toString().padLeft(2, '0')}:'
                    '${(config.reminderMinutes % 60).toString().padLeft(2, '0')}',
                  ),
                ),
              ),
          ],
          if (!local) ...[
            heading('Token'),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: Text('${config.repo.host.kind.label} token'),
              subtitle: Text(
                warning ??
                    (expires == null
                        ? 'Stored on this device.'
                        : 'Expires '
                              '${dayLabel(LocalDate.of(expires.toLocal()), now)}.'),
                style: warning == null
                    ? null
                    : TextStyle(color: theme.colorScheme.error),
              ),
              trailing: FilledButton.tonal(
                onPressed: () => context.push('/settings/token'),
                child: const Text('Replace'),
              ),
            ),
            if (status.fixInSettings)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Sync can\'t use the token. Replace it with a new one.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            heading('This device'),
            ListTile(
              leading: Icon(Icons.link_off, color: theme.colorScheme.error),
              title: Text(
                'Disconnect',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              subtitle: const Text(
                'Stop syncing and forget the token. Tasks stay in the repo.',
              ),
              onTap: () => _disconnect(context, ref, config.repo),
            ),
          ],
          heading('About'),
          ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/icon/icon_512.png',
                width: 44,
                height: 44,
              ),
            ),
            title: Text(env.version.isEmpty ? 'Geas' : 'Geas ${env.version}'),
            subtitle: const Text(
              'Tasks as Markdown files, in your own repo or on this device. A '
              'geas is a '
              'binding obligation, from Irish myth.',
            ),
          ),
          if (update != null)
            ListTile(
              leading: Icon(
                Icons.system_update_alt,
                color: theme.colorScheme.primary,
              ),
              title: Text('Geas $update is out'),
              subtitle: const Text('See what\'s new and download it.'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => env.openUrl(update.page),
            ),
          if (env.latestRelease != null)
            SwitchListTile(
              secondary: const Icon(Icons.update),
              title: const Text('Check for new versions'),
              subtitle: const Text(
                'Once a day, asks GitHub for the latest release of Geas. '
                'Nothing about you or this device is sent.',
              ),
              value: config.updateCheck,
              onChanged: (on) => ref
                  .read(configProvider.notifier)
                  .save(config.copyWith(updateCheck: on)),
            ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Help'),
            subtitle: const Text(
              'The wiki: setting up, every feature, troubleshooting.',
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => env.openUrl(Uri.parse(helpUrl)),
          ),
          ListTile(
            leading: const Icon(Icons.coffee_outlined),
            title: const Text('Buy me a coffee'),
            subtitle: const Text(
              'Geas is free. If it keeps you on top of things, a tip keeps '
              'it going.',
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => env.openUrl(Uri.parse(tipUrl)),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('Source code'),
            subtitle: const Text(
              'On GitHub. Free software under the AGPL-3.0 license.',
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => env.openUrl(Uri.parse(sourceUrl)),
          ),
        ],
      ),
    );
  }

  Future<void> _disconnect(
    BuildContext context,
    WidgetRef ref,
    RepoRef repo,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disconnect this device?'),
        content: Text(
          'It stops syncing with $repo and forgets its token. Edits not yet '
          'synced stay on this device until you connect again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (yes ?? false) {
      await ref.read(syncProvider.notifier).sync();
      await ref.read(configProvider.notifier).disconnect();
    }
  }
}

/// "Every 15 minutes", "Every hour", "Every 2 hours".
String _everyLabel(int minutes) => minutes < 60
    ? 'Every $minutes minutes'
    : minutes == 60
    ? 'Every hour'
    : minutes % 60 == 0
    ? 'Every ${minutes ~/ 60} hours'
    : 'Every $minutes minutes';

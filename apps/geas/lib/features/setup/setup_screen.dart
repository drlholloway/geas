import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geas_core/geas_core.dart';

import '../../state/environment.dart';
import '../../state/session.dart';
import '../../state/store.dart';
import '../../state/sync.dart';

/// The same three steps as `geas setup`: name this device, make or pick the
/// private data repo on GitHub or GitLab, and make a token for it.
///
/// The first run also offers to skip all that and keep everything on this
/// device. With [replaceToken], only the token step, for the repo already
/// set up. With [fromLocal], for a device that has kept its data to
/// itself and is now connecting a repo.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({
    super.key,
    this.replaceToken = false,
    this.fromLocal = false,
  });

  final bool replaceToken;
  final bool fromLocal;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late final TextEditingController _device;
  late final TextEditingController _owner;
  late final TextEditingController _name;
  late final TextEditingController _server;
  final _token = TextEditingController();

  /// Where the repo is: GitHub, or GitLab at [_server].
  var _kind = HostKind.github;
  var _busy = false;
  String? _error;

  /// A link the browser didn't open, shown to copy instead.
  Uri? _unopened;

  @override
  void initState() {
    super.initState();
    final config = ref.read(configProvider).value;
    _device = TextEditingController(
      text: config?.device ?? ref.read(environmentProvider).hostname,
    );
    final repo = config == null || config.repo.isLocal ? null : config.repo;
    _owner = TextEditingController(text: repo?.owner ?? '');
    _name = TextEditingController(text: repo?.name ?? 'geas-data');
    _kind = repo?.host.kind ?? HostKind.github;
    _server = TextEditingController(
      text: repo?.host.kind == HostKind.gitlab ? repo!.host.domain : '',
    );
    for (final c in [_device, _owner, _name, _server, _token]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_device, _owner, _name, _server, _token]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The host as chosen so far, or null if the server's address won't do.
  Host? get _host {
    if (_kind != HostKind.gitlab) return Host.github;
    try {
      return Host.parse('gitlab', _server.text);
    } on FormatException {
      return null;
    }
  }

  /// The repo as typed so far, or null if it isn't a valid name yet.
  RepoRef? get _repo {
    final host = _host;
    if (host == null) return null;
    try {
      return RepoRef.parse(
        '${_owner.text.trim()}/${_name.text.trim()}',
        host: host,
      );
    } on FormatException {
      return null;
    }
  }

  String get _deviceName => _device.text.trim();

  Future<void> _open(Uri url) async {
    final opened = await ref.read(environmentProvider).openUrl(url);
    if (mounted) setState(() => _unopened = opened ? null : url);
  }

  Future<void> _connect() async {
    final repo = _repo;
    final token = _token.text.trim();
    if (repo == null || _deviceName.isEmpty || token.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(configProvider.notifier)
          .connect(repo: repo, device: _deviceName, token: token);
      if (!mounted) return;
      if (widget.replaceToken) {
        unawaited(ref.read(syncProvider.notifier).sync());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              repo.host.kind == HostKind.gitlab
                  ? 'Token replaced. Revoke the old one on GitLab under '
                        'Preferences, Access tokens.'
                  : 'Token replaced. Delete the old one on GitHub under '
                        'Settings, Developer settings, Personal access '
                        'tokens.',
            ),
          ),
        );
        Navigator.of(context).pop();
      } else if (widget.fromLocal) {
        unawaited(ref.read(syncProvider.notifier).sync());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connected. Syncing with $repo.')),
        );
        Navigator.of(context).pop();
      }
    } on TokenProblem catch (e) {
      _fail(e.message);
    } on Exception catch (e) {
      _fail(
        isNetworkError(e)
            ? 'Couldn\'t reach ${repo.host.kind.label}. Check the '
                  'connection${repo.host.address == null ? '' : ' and the server\'s address'} '
                  'and try again.'
            : describeSyncError(e, repo),
      );
    }
  }

  /// Skips the repo and the token: this device keeps its own data.
  Future<void> _useLocal() async {
    setState(() => _busy = true);
    final device = _deviceName.isEmpty
        ? ref.read(environmentProvider).hostname
        : _deviceName;
    await ref.read(configProvider.notifier).useLocal(device: device);
  }

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _busy = false;
        _error = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repo = _repo;
    final token = _token.text.trim();
    final ready =
        !_busy && repo != null && _deviceName.isNotEmpty && token.isNotEmpty;
    final today = LocalDate.of(ref.watch(clockProvider)());
    final replace = widget.replaceToken;
    final gitlab = _kind == HostKind.gitlab;
    final site = _kind.label;

    final steps = <Widget>[
      if (!replace) ...[
        _Step(
          number: 1,
          title: 'This device',
          children: [
            TextField(
              controller: _device,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Device name',
                helperText: 'Names this device in sync commits.',
              ),
            ),
          ],
        ),
        _Step(
          number: 2,
          title: 'The data repo',
          children: [
            SegmentedButton<HostKind>(
              segments: const [
                ButtonSegment(value: HostKind.github, label: Text('GitHub')),
                ButtonSegment(value: HostKind.gitlab, label: Text('GitLab')),
              ],
              selected: {_kind},
              showSelectedIcon: false,
              onSelectionChanged: _busy
                  ? null
                  : (chosen) => setState(() => _kind = chosen.single),
            ),
            const SizedBox(height: 12),
            Text(
              'A private $site ${gitlab ? 'project' : 'repo'} holds your '
              'tasks. Already have one? Fill in its name and go on to '
              'step 3.',
            ),
            if (gitlab) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _server,
                enabled: !_busy,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Server',
                  hintText: 'gitlab.com',
                  helperText:
                      'Leave empty for gitlab.com, or give your own '
                      'server\'s address.',
                  errorText: _host == null
                      ? 'That isn\'t a server address.'
                      : null,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _owner,
                    enabled: !_busy,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: gitlab
                          ? 'GitLab user or group'
                          : 'GitHub account',
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 16, 8, 0),
                  child: Text('/'),
                ),
                Expanded(
                  child: TextField(
                    controller: _name,
                    enabled: !_busy,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: gitlab ? 'Project' : 'Repo',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: repo == null || _busy
                  ? null
                  : () => _open(newRepoUrl(repo)),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text('Create it on $site'),
            ),
            const SizedBox(height: 4),
            if (repo != null)
              Text(newRepoAdvice(repo), style: theme.textTheme.bodySmall),
          ],
        ),
      ],
      _Step(
        number: replace ? null : 3,
        title: replace ? 'A new token for $repo' : 'A token for this device',
        children: [
          Text(
            'Each device has its own token. '
            '${tokenFormIntro(repo?.host ?? Host(_kind))}',
          ),
          const SizedBox(height: 8),
          for (final (index, step) in tokenFormSteps(
            repo ?? RepoRef('the', 'repo', host: Host(_kind)),
          ).indexed)
            _Numbered(index + 1, step),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: repo == null || _deviceName.isEmpty || _busy
                ? null
                : () => _open(newTokenUrl(repo, _deviceName, today)),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Open the token form'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Paste the token'),
            onSubmitted: (_) => ready ? _connect() : null,
          ),
          if (!gitlab && token.startsWith('ghp_')) ...[
            const SizedBox(height: 8),
            Text(
              'That\'s a classic token, which can reach every repo you can. '
              'A fine-grained token limited to ${repo ?? 'the data repo'} '
              'is safer.',
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    ];

    return Scaffold(
      appBar: replace
          ? AppBar(title: const Text('Replace the token'))
          : widget.fromLocal
          ? AppBar(title: const Text('Connect a repo'))
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.fromLocal)
                    const Text(
                      'A private repo on GitHub or GitLab will hold your '
                      'tasks, and each device syncs with its own token. '
                      'What\'s on this device goes into it.',
                    )
                  else if (!replace) ...[
                    Text(
                      'Set up Geas',
                      style: theme.textTheme.headlineMedium!.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Geas keeps your tasks in a private repo on GitHub or '
                      'GitLab, and each device syncs with its own token.',
                    ),
                  ],
                  ...steps,
                  if (_unopened != null) ...[
                    const SizedBox(height: 16),
                    const Text('The browser didn\'t open. Copy this link:'),
                    SelectableText('$_unopened'),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: ready ? _connect : null,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(replace ? 'Replace' : 'Connect'),
                    ),
                  ),
                  if (!replace && !widget.fromLocal) ...[
                    const Divider(height: 48),
                    Text(
                      'Or use this device only',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'No account and no token. Your tasks stay on this '
                      'device and nothing syncs. You can connect a repo '
                      'later in Settings, and what\'s here goes with it.',
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _busy ? null : _useLocal,
                      child: const Text('Use this device only'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({this.number, required this.title, required this.children});

  final int? number;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (number != null) ...[
                CircleAvatar(
                  radius: 13,
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  child: Text(
                    '$number',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _Numbered extends StatelessWidget {
  const _Numbered(this.number, this.text);

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8, top: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 20, child: Text('$number.')),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

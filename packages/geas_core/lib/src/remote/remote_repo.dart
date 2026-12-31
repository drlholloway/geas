/// What kind of place a data repo is kept.
enum HostKind {
  github('GitHub'),
  gitlab('GitLab'),

  /// Nowhere but this device: nothing to sync with.
  local('This device');

  const HostKind(this.label);

  final String label;

  /// As written in a device's config; anything unknown throws.
  static HostKind parse(String text) => values.firstWhere(
        (k) => k.name == text.trim().toLowerCase(),
        orElse: () => throw FormatException(
          'Host must be one of ${values.map((k) => k.name).join(', ')}, '
          'got "$text".',
        ),
      );
}

/// Where a data repo is kept: github.com, gitlab.com, a self-hosted server
/// at [address], or only this device.
class Host {
  const Host(this.kind, [this.address]);

  /// Parses a device's config: the kind, github if missing, and the
  /// address of a self-hosted server, such as `https://gitlab.example.com`.
  factory Host.parse(String? kind, [String? address]) {
    final parsed = kind == null ? HostKind.github : HostKind.parse(kind);
    final text = address?.trim() ?? '';
    if (text.isEmpty) return Host(parsed);
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (uri == null || uri.host.isEmpty) {
      throw FormatException('"$address" isn\'t a server address.');
    }
    // Only the origin and any path the server is under; never a query.
    final path = uri.path.replaceAll(RegExp(r'/+$'), '');
    final origin = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    );
    return Host(parsed, origin == Host(parsed).web ? null : origin);
  }

  static const github = Host(HostKind.github);
  static const gitlab = Host(HostKind.gitlab);
  static const local = Host(HostKind.local);

  final HostKind kind;

  /// The address of a self-hosted server, or null for the public one.
  final Uri? address;

  bool get isLocal => kind == HostKind.local;

  /// The site itself, where repos and tokens are made.
  Uri get web =>
      address ??
      switch (kind) {
        HostKind.github => Uri.https('github.com'),
        HostKind.gitlab => Uri.https('gitlab.com'),
        HostKind.local => Uri(),
      };

  /// The site's name without the scheme, like `gitlab.example.com`.
  String get domain => web.hasPort ? '${web.host}:${web.port}' : web.host;

  /// A page on the site, under any path a self-hosted server is at.
  Uri page(String path, [Map<String, String>? query]) => web.replace(
        path: '${web.path}$path',
        queryParameters: query,
      );

  @override
  bool operator ==(Object other) =>
      other is Host && other.kind == kind && other.address == address;

  @override
  int get hashCode => Object.hash(kind, address);

  @override
  String toString() => isLocal ? 'this device' : domain;
}

/// A data repo: `owner/name` on a [host]. On GitLab the owner may be a
/// group inside groups, like `team/personal`.
class RepoRef {
  const RepoRef(this.owner, this.name, {this.host = Host.github});

  /// Parses `owner/name`, throwing [FormatException] for anything else.
  /// GitLab allows more than one level of owner.
  factory RepoRef.parse(String text, {Host host = Host.github}) {
    final parts = text.trim().split('/');
    final nested = host.kind == HostKind.gitlab;
    if (parts.length < 2 ||
        (!nested && parts.length != 2) ||
        parts.any((p) => p.trim().isEmpty)) {
      throw FormatException('Expected owner/name, got "$text".');
    }
    return RepoRef(
      parts.sublist(0, parts.length - 1).join('/'),
      parts.last,
      host: host,
    );
  }

  /// No repo: the data is kept on this device only.
  static const local = RepoRef('', '', host: Host.local);

  final String owner;
  final String name;
  final Host host;

  /// Kept on this device only, with nothing to sync with.
  bool get isLocal => host.isLocal;

  /// `owner/name`, as the host knows it.
  String get path => '$owner/$name';

  /// The repo's page on its host.
  Uri get web => host.page('/$path');

  /// The directories a device keeps its copy under: the owner and name on
  /// github.com, as before there were other hosts; elsewhere the host's
  /// name comes first. No GitHub account can be named like either, since
  /// those names have no dots or underscores.
  List<String> get storePath => switch (host) {
        Host.github => [owner, name],
        Host(isLocal: true) => const ['_local'],
        _ => [host.domain.replaceAll(':', '_'), ...owner.split('/'), name],
      };

  /// What names this repo's token in a device's secret store: the path
  /// alone on github.com, as before there were other hosts.
  String get tokenKey => host == Host.github ? path : '${host.domain}/$path';

  @override
  bool operator ==(Object other) =>
      other is RepoRef &&
      other.owner == owner &&
      other.name == name &&
      other.host == host;

  @override
  int get hashCode => Object.hash(owner, name, host);

  /// As shown to the user: `owner/name` on github.com, with the host in
  /// front elsewhere.
  @override
  String toString() => switch (host) {
        Host.github => path,
        Host(isLocal: true) => 'this device',
        _ => '${host.domain}/$path',
      };
}

/// A non-success response from the host's API.
class RemoteException implements Exception {
  const RemoteException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'API error $statusCode: $message';
}

/// The host refused a push because the branch has moved since its head was
/// read: another device pushed first.
class NotFastForwardException extends RemoteException {
  const NotFastForwardException(String message) : super(422, message);
}

/// The file a [RemoteRepo.createFile] call would make is already there.
class FileExistsException extends RemoteException {
  const FileExistsException(String message) : super(409, message);
}

/// What a token can do in a repository.
class RepoAccess {
  const RepoAccess({required this.canWrite, this.tokenExpires});

  /// Whether it can push, which sync needs.
  final bool canWrite;

  /// When the token expires, or null if it doesn't or the host didn't say.
  final DateTime? tokenExpires;
}

/// What Geas needs from the host of a data repo, bound to one repository
/// and one branch: read the files at a commit, and commit changes on top
/// of one.
///
/// Sync and merge logic talk to this interface only, so tests run against
/// `FakeRemote` from `package:geas_core/testing.dart`.
abstract interface class RemoteRepo {
  RepoRef get repo;

  /// The branch that holds the data, normally `main`.
  String get branch;

  /// What the token can do in [repo]. Throws [RemoteException] with status
  /// 404 if the repo doesn't exist or the token can't see it.
  Future<RepoAccess> checkAccess();

  /// The commit at the tip of [branch], or null if the repository is empty
  /// or has no such branch.
  Future<String?> branchHead();

  /// Every file at [commit], as path to git blob SHA.
  Future<Map<String, String>> readTree(String commit);

  Future<List<int>> readBlob(String sha);

  /// Commits changes on top of [head], which the caller read with
  /// [branchHead] and merged against: [added] are new files, [updated]
  /// replace files that were there at [head], and [removed] are deleted.
  ///
  /// Throws [NotFastForwardException] if another device has pushed since
  /// in a way that touches this change, so the caller can merge again.
  ///
  /// Returns the commit whose files the caller now has: the new commit,
  /// or, on a host that only checks the files being changed, [head] when
  /// the new commit also carries another device's changes to other files.
  /// The caller's next sync then fetches those.
  Future<String> push({
    required String head,
    required String message,
    Map<String, List<int>> added = const {},
    Map<String, List<int>> updated = const {},
    Set<String> removed = const {},
  });

  /// The contents of [path] on [branch], or null if there is no such file.
  /// An empty repository has no files.
  ///
  /// Throws [RemoteException] if the repository itself can't be reached.
  Future<List<int>?> readFile(String path);

  /// Creates [path] on [branch] in a commit of its own. Unlike [push],
  /// this works on an empty repository, so it is how `geas init` makes the
  /// first commit. Throws [FileExistsException] if the file is already
  /// there.
  Future<void> createFile(
    String path,
    List<int> content, {
    required String message,
  });
}

/// A GitHub repository, as `owner/name`.
class RepoRef {
  const RepoRef(this.owner, this.name);

  /// Parses `owner/name`, throwing [FormatException] for anything else.
  factory RepoRef.parse(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 2 || parts.any((p) => p.isEmpty)) {
      throw FormatException('Expected owner/name, got "$text".');
    }
    return RepoRef(parts[0], parts[1]);
  }

  final String owner;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is RepoRef && other.owner == owner && other.name == name;

  @override
  int get hashCode => Object.hash(owner, name);

  @override
  String toString() => '$owner/$name';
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

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'git_hash.dart';
import 'remote_repo.dart';

/// In-memory [RemoteRepo] for tests: blobs, trees, commits and one branch
/// that only moves forward. Starts as an empty repository.
class FakeRemote implements RemoteRepo {
  FakeRemote({
    this.repo = const RepoRef('owner', 'geas-data'),
    this.checksFiles = false,
  });

  /// How a push is refused. False, as on GitHub: if anything at all was
  /// pushed since its head. True, as on GitLab: only if a file it changes
  /// was, and otherwise it lands on top of whatever is there.
  final bool checksFiles;

  @override
  final RepoRef repo;

  @override
  final String branch = 'main';

  final _blobs = <String, List<int>>{};
  final _trees = <String, Map<String, String>>{};
  final _commits = <String, _Commit>{};
  String? _head;
  var _serial = 0;

  /// Runs as each [push] reaches the branch, so a test can push from
  /// "another device" between a sync's read and its write.
  Future<void> Function()? beforePush;

  /// How many blobs have been downloaded.
  int blobReads = 0;

  /// The commit at the tip of the branch.
  String? get head => _head;

  /// Files at the tip of the branch.
  Map<String, List<int>> get files => {
        for (final MapEntry(key: path, value: sha) in _headTree.entries)
          path: _blobs[sha]!,
      };

  /// Commit messages from the first commit to the tip.
  List<String> get commits {
    final messages = <String>[];
    for (var sha = _head; sha != null;) {
      final commit = _commits[sha]!;
      messages.add(commit.message);
      sha = commit.parents.isEmpty ? null : commit.parents.first;
    }
    return messages.reversed.toList();
  }

  /// Commits [changes] straight onto the branch (null deletes a file), as a
  /// hand edit on the host or another device would.
  void commit(Map<String, List<int>?> changes, {String message = 'push'}) {
    final tree = Map.of(_headTree);
    changes.forEach((path, content) {
      if (content == null) {
        tree.remove(path);
      } else {
        tree[path] = _storeBlob(content);
      }
    });
    final head = _head;
    _head = _storeCommit(message, _storeTree(tree), [if (head != null) head]);
  }

  Map<String, String> get _headTree {
    final head = _head;
    return head == null ? const {} : _trees[_commits[head]!.tree]!;
  }

  @override
  Future<List<int>?> readFile(String path) async {
    final sha = _headTree[path];
    return sha == null ? null : _blobs[sha];
  }

  @override
  Future<void> createFile(
    String path,
    List<int> content, {
    required String message,
  }) async {
    if (_headTree.containsKey(path)) {
      throw const FileExistsException('A file with this name already exists');
    }
    commit({path: content}, message: message);
  }

  /// What [checkAccess] reports; set [access] to null for a repo the token
  /// can't see.
  RepoAccess? access = const RepoAccess(canWrite: true);

  @override
  Future<RepoAccess> checkAccess() async =>
      access ?? (throw RemoteException(404, 'Repository $repo not found.'));

  @override
  Future<String?> branchHead() async => _head;

  @override
  Future<Map<String, String>> readTree(String commit) async =>
      Map.of(_trees[_commit(commit).tree]!);

  @override
  Future<List<int>> readBlob(String sha) async {
    final blob = _blobs[sha];
    if (blob == null) throw RemoteException(404, 'No blob $sha');
    blobReads++;
    return List.of(blob);
  }

  @override
  Future<String> push({
    required String head,
    required String message,
    Map<String, List<int>> added = const {},
    Map<String, List<int>> updated = const {},
    Set<String> removed = const {},
  }) async {
    final was = _trees[_commit(head).tree]!;
    await beforePush?.call();
    final tip = _head!;
    final now = _headTree;
    if (checksFiles) {
      // Each file must be as it was at [head]: still missing, or unchanged.
      for (final path in added.keys) {
        if (now.containsKey(path)) {
          throw const NotFastForwardException(
              'A file with this name already exists');
        }
      }
      for (final path in [...updated.keys, ...removed]) {
        if (now[path] != was[path]) {
          throw NotFastForwardException(
              'The file has changed since you started editing it: $path');
        }
      }
    } else if (tip != head) {
      throw const NotFastForwardException('Update is not a fast forward');
    }
    final tree = Map.of(now);
    for (final MapEntry(key: path, value: content)
        in {...added, ...updated}.entries) {
      tree[path] = _storeBlob(content);
    }
    for (final path in removed) {
      tree.remove(path);
    }
    _head = _storeCommit(message, _storeTree(tree), [tip]);
    return tip == head ? _head! : head;
  }

  _Commit _commit(String sha) =>
      _commits[sha] ?? (throw RemoteException(404, 'No commit $sha'));

  String _storeBlob(List<int> content) {
    final sha = gitBlobSha(content);
    _blobs[sha] = List.of(content);
    return sha;
  }

  String _storeTree(Map<String, String> tree) {
    final paths = tree.keys.toList()..sort();
    final sha = _hash(['tree', for (final p in paths) '$p ${tree[p]}']);
    _trees[sha] = Map.of(tree);
    return sha;
  }

  String _storeCommit(String message, String tree, List<String> parents) {
    final sha = _hash(['commit', tree, ...parents, message, '${_serial++}']);
    _commits[sha] = _Commit(message, tree, List.of(parents));
    return sha;
  }

  // SHA-1 as git uses it, to name the fake's objects; nothing is secured
  // by it.
  static String _hash(List<String> parts) =>
      sha1.convert(utf8.encode(parts.join('\n'))).toString();
}

class _Commit {
  _Commit(this.message, this.tree, this.parents);

  final String message;
  final String tree;
  final List<String> parents;
}

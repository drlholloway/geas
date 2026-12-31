import 'dart:convert';

import 'package:http/http.dart' as http;

import 'remote_repo.dart';

/// A data repo on gitlab.com or a self-hosted GitLab, through its REST API
/// (v4), authenticated with a personal or project access token that has
/// the `api` scope.
///
/// GitLab has no calls for blobs, trees and refs. A push is one commit
/// call with an action for each file, and what keeps two devices from
/// overwriting each other is `last_commit_id` on each update and delete:
/// GitLab refuses the commit if that file changed on the branch after the
/// commit named there.
class GitLabRemote implements RemoteRepo {
  GitLabRemote(
    this.repo, {
    required String token,
    this.branch = 'main',
    http.Client? httpClient,
  })  : _token = token,
        _http = httpClient ?? http.Client();

  @override
  final RepoRef repo;
  @override
  final String branch;
  final String _token;
  final http.Client _http;

  /// The API's address for the project, with [path] under it. The project
  /// is named by its full path with the slashes escaped, and so are files.
  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse(
      '${repo.host.page('/api/v4/projects/')}'
      '${Uri.encodeComponent(repo.path)}$path',
    );
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Map<String, String> get _headers => {
        'PRIVATE-TOKEN': _token,
        'User-Agent': 'geas',
      };

  Map<String, String> get _jsonHeaders =>
      {..._headers, 'Content-Type': 'application/json'};

  static String _file(String path) =>
      '/repository/files/${Uri.encodeComponent(path)}';

  @override
  Future<RepoAccess> checkAccess() async {
    final project = await _project();
    // The branch says whether this token may push to it, which a protected
    // branch can refuse even a member. An empty repo has no branch yet, so
    // there the member's role has to do: Developer or above.
    final response = await _http.get(
      _uri('/repository/branches/${Uri.encodeComponent(branch)}'),
      headers: _headers,
    );
    final bool canWrite;
    if (response.statusCode == 200) {
      canWrite = _json(response)['can_push'] == true;
    } else if (response.statusCode == 404) {
      canWrite = _accessLevel(project) >= _developer;
    } else {
      throw _error(response);
    }
    return RepoAccess(canWrite: canWrite, tokenExpires: await _tokenExpires());
  }

  static const _developer = 30;

  /// The token's role in the project, directly or through its group; 0 if
  /// GitLab didn't say.
  static int _accessLevel(Map<String, dynamic> project) {
    final permissions = project['permissions'];
    if (permissions is! Map) return 0;
    var level = 0;
    for (final key in const ['project_access', 'group_access']) {
      final access = permissions[key];
      if (access is Map && access['access_level'] is int) {
        final found = access['access_level'] as int;
        if (found > level) level = found;
      }
    }
    return level;
  }

  /// When the token expires, at the start of that day in UTC as GitLab
  /// counts it; null if it doesn't, or GitLab won't say for this kind of
  /// token.
  Future<DateTime?> _tokenExpires() async {
    final response = await _http.get(
      repo.host.page('/api/v4/personal_access_tokens/self'),
      headers: _headers,
    );
    if (response.statusCode != 200) return null;
    final expires = _json(response)['expires_at'];
    return expires is String ? DateTime.tryParse('${expires}T00:00:00Z') : null;
  }

  @override
  Future<String?> branchHead() async {
    final response = await _http.get(
      _uri('/repository/branches/${Uri.encodeComponent(branch)}'),
      headers: _headers,
    );
    if (response.statusCode == 200) {
      return (_json(response)['commit'] as Map)['id'] as String;
    }
    if (response.statusCode == 404) {
      // No such branch, as in an empty repo; or no such project.
      await _project();
      return null;
    }
    throw _error(response);
  }

  @override
  Future<Map<String, String>> readTree(String commit) async {
    final files = <String, String>{};
    Uri? next = _uri('/repository/tree', {
      'ref': commit,
      'recursive': 'true',
      'per_page': '100',
      'pagination': 'keyset',
    });
    while (next != null) {
      final response = await _http.get(next, headers: _headers);
      if (response.statusCode != 200) throw _error(response);
      for (final entry in jsonDecode(response.body) as List<dynamic>) {
        if (entry['type'] == 'blob') {
          files[entry['path'] as String] = entry['id'] as String;
        }
      }
      next = nextPage(response.headers['link']);
    }
    return files;
  }

  @override
  Future<List<int>> readBlob(String sha) async {
    final response = await _http.get(
      _uri('/repository/blobs/$sha/raw'),
      headers: _headers,
    );
    if (response.statusCode != 200) throw _error(response);
    return response.bodyBytes;
  }

  @override
  Future<String> push({
    required String head,
    required String message,
    Map<String, List<int>> added = const {},
    Map<String, List<int>> updated = const {},
    Set<String> removed = const {},
  }) async {
    Map<String, Object?> put(String action, String path, List<int> content) => {
          'action': action,
          'file_path': path,
          'content': base64Encode(content),
          'encoding': 'base64',
        };
    final response = await _http.post(
      _uri('/repository/commits'),
      headers: _jsonHeaders,
      body: jsonEncode({
        'branch': branch,
        'commit_message': message,
        'actions': [
          // Refused if the file is there by now.
          for (final MapEntry(key: path, value: content) in added.entries)
            put('create', path, content),
          // Refused if the file changed on the branch after [head].
          for (final MapEntry(key: path, value: content) in updated.entries)
            {...put('update', path, content), 'last_commit_id': head},
          for (final path in removed)
            {'action': 'delete', 'file_path': path, 'last_commit_id': head},
        ],
      }),
    );
    if (response.statusCode != 201) {
      final error = _error(response);
      if (response.statusCode == 400 && _lostRace.hasMatch(error.message)) {
        throw NotFastForwardException(error.message);
      }
      throw error;
    }
    final body = _json(response);
    final parents = body['parent_ids'];
    // On top of another device's commit to other files: this device doesn't
    // have those yet, so it still only matches [head].
    final onHead = parents is List && parents.length == 1 && parents[0] == head;
    return onHead ? body['id'] as String : head;
  }

  /// What GitLab says when a file a commit creates is there, one it
  /// changes has changed, or one it changes is gone.
  static final _lostRace = RegExp(
    r'has changed since|already exists|doesn.t exist',
    caseSensitive: false,
  );

  @override
  Future<List<int>?> readFile(String path) async {
    final response = await _http.get(
      _uri('${_file(path)}/raw', {'ref': branch}),
      headers: _headers,
    );
    if (response.statusCode == 200) return response.bodyBytes;
    if (response.statusCode == 404) {
      // GitLab answers 404 for a missing file, a missing branch and a
      // project the token can't see. Tell the last apart.
      await _project();
      return null;
    }
    throw _error(response);
  }

  @override
  Future<void> createFile(
    String path,
    List<int> content, {
    required String message,
  }) async {
    final response = await _http.post(
      _uri(_file(path)),
      headers: _jsonHeaders,
      body: jsonEncode({
        'branch': branch,
        'commit_message': message,
        'content': base64Encode(content),
        'encoding': 'base64',
      }),
    );
    if (response.statusCode == 201) return;
    final error = _error(response);
    if (response.statusCode == 400 &&
        error.message.contains('already exists')) {
      throw FileExistsException(error.message);
    }
    throw error;
  }

  /// The project, or a 404 that says what that means here.
  Future<Map<String, dynamic>> _project() async {
    final response = await _http.get(_uri(''), headers: _headers);
    if (response.statusCode == 404) {
      throw RemoteException(
        404,
        'Project $repo not found, or the token has no access to it.',
      );
    }
    if (response.statusCode != 200) throw _error(response);
    return _json(response);
  }

  Map<String, dynamic> _json(http.Response response) =>
      jsonDecode(response.body) as Map<String, dynamic>;

  /// GitLab's errors are `{"message": …}` or `{"error": …}`, and the
  /// message is sometimes a map of fields to problems.
  RemoteException _error(http.Response response) {
    var message = response.reasonPhrase ?? 'request failed';
    try {
      final body = jsonDecode(response.body);
      if (body is Map) {
        final said =
            body['message'] ?? body['error_description'] ?? body['error'];
        if (said is String) {
          message = said;
        } else if (said != null) {
          message = jsonEncode(said);
        }
      }
    } on FormatException {
      // Not JSON; keep the reason phrase.
    }
    return RemoteException(response.statusCode, message);
  }
}

final _nextLink = RegExp(r'<([^>]+)>\s*;\s*rel="?next"?');

/// The address of the next page in a `Link` header, or null on the last.
Uri? nextPage(String? link) {
  final match = _nextLink.firstMatch(link ?? '');
  return match == null ? null : Uri.tryParse(match[1]!);
}

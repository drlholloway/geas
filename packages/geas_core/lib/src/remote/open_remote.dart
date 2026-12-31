import 'package:http/http.dart' as http;

import 'github_remote.dart';
import 'gitlab_remote.dart';
import 'remote_repo.dart';

/// The data repo [repo] on its host, reached with [token].
///
/// A device that keeps its data to itself has no remote; asking for one is
/// a bug in the caller.
RemoteRepo openRemote(RepoRef repo, String token, {http.Client? httpClient}) =>
    switch (repo.host.kind) {
      HostKind.github =>
        GitHubRemote(repo, token: token, httpClient: httpClient),
      HostKind.gitlab =>
        GitLabRemote(repo, token: token, httpClient: httpClient),
      HostKind.local =>
        throw StateError('A device with no data repo has nothing to sync.'),
    };

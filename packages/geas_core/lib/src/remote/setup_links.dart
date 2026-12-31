import '../local_date.dart';
import 'remote_repo.dart';

// Links to the host's forms, filled in for setting Geas up, and what
// setup says about them. Neither GitHub nor GitLab has an API for creating
// these tokens, so the CLI and app open the forms instead.

/// Days a new GitHub token lasts: the most GitHub allows.
const tokenLifetimeDays = 366;

/// The name setup gives this device's token. Token names are unique per
/// account and, on GitHub, at most 40 characters, so the date goes on the
/// end and the device is cut to fit.
String _tokenName(String device, LocalDate today) {
  var label = 'Geas $device';
  if (label.length > 29) label = label.substring(0, 29).trimRight();
  return '$label $today';
}

/// The host's form for a new token, filled in for Geas on [device].
///
/// GitHub: a fine-grained token with the name, description, owner, a
/// year's expiry and Contents read and write. GitHub can't pre-select the
/// repository.
///
/// GitLab: a personal access token with the name, description and the
/// `api` scope, which writing through GitLab's API needs. GitLab can't
/// pre-fill the expiry, and a personal token isn't limited to a project.
Uri newTokenUrl(RepoRef repo, String device, LocalDate today) {
  final description = 'Lets Geas on $device sync tasks with ${repo.path}.';
  return switch (repo.host.kind) {
    HostKind.gitlab =>
      repo.host.page('/-/user_settings/personal_access_tokens', {
        'name': _tokenName(device, today),
        'description': '$description Made by Geas setup.',
        'scopes': 'api',
      }),
    _ => repo.host.page('/settings/personal-access-tokens/new', {
        'name': _tokenName(device, today),
        'description': '$description Repository access: only ${repo.path}. '
            'Made by Geas setup.',
        'target_name': repo.owner,
        'expires_in': '$tokenLifetimeDays',
        'contents': 'write',
      }),
  };
}

/// The host's form for a new private repository named [repo]. GitHub's
/// comes filled in; GitLab's can't be.
Uri newRepoUrl(RepoRef repo) => switch (repo.host.kind) {
      HostKind.gitlab => repo.host.page('/projects/new').replace(
            fragment: 'blank_project',
          ),
      _ => repo.host.page('/new', {
          'owner': repo.owner,
          'name': repo.name,
          'visibility': 'private',
          'description': dataRepoDescription,
        }),
    };

/// Where a device's old tokens are listed, to delete one that's been
/// replaced.
Uri tokensUrl(Host host) => switch (host.kind) {
      HostKind.gitlab => host.page('/-/user_settings/personal_access_tokens'),
      _ => host.page('/settings/personal-access-tokens'),
    };

/// What to do on the host's new-repository form, after [newRepoUrl].
String newRepoAdvice(RepoRef repo) => switch (repo.host.kind) {
      HostKind.gitlab => 'Name the project ${repo.name}, put it under '
          '${repo.owner}, set Visibility Level to Private, and click '
          '"Create project".',
      _ => 'The form is filled in. Check it says Private, then click '
          '"Create repository".',
    };

/// What the host's token form comes filled in with, and why the rest is
/// by hand.
String tokenFormIntro(Host host) => switch (host.kind) {
      HostKind.gitlab => 'GitLab\'s form comes filled in with the name and '
          'the scope (api, which syncing through GitLab\'s API needs). A '
          'personal access token reaches every project your account can; '
          'for one limited to this project, make a project access token '
          'there instead, with the Maintainer role and the api scope.',
      _ => 'GitHub\'s form comes filled in with the name, a one-year expiry '
          'and the permission (Contents: read and write). GitHub can\'t '
          'pick the repo for you, so:',
    };

/// The steps left to do by hand on the token form, in order.
List<String> tokenFormSteps(RepoRef repo) => switch (repo.host.kind) {
      HostKind.gitlab => const [
          'Pick an expiry date; GitLab allows up to a year.',
          'Click "Create token" and copy it.',
        ],
      _ => [
          'Under "Repository access", choose "Only select repositories" '
              'and pick $repo.',
          'Click "Generate token" and copy it.',
        ],
    };

/// The description setup gives a new data repo.
const dataRepoDescription = 'Geas tasks';

/// Why a token won't do for a data repo, worded as advice.
class TokenProblem implements Exception {
  const TokenProblem(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Checks that the token behind [client] can push to its repo. Throws
/// [TokenProblem] with advice when it can't; other errors, like a network
/// failure, pass through.
Future<RepoAccess> checkTokenAccess(RemoteRepo client) async {
  final repo = client.repo;
  final RepoAccess access;
  try {
    access = await client.checkAccess();
  } on RemoteException catch (e) {
    throw _tokenProblem(repo, e) ?? e;
  }
  if (!access.canWrite) {
    throw TokenProblem(switch (repo.host.kind) {
      HostKind.gitlab => 'The token can read $repo but not push to its '
          '${client.branch} branch. Its account needs the Developer role or '
          'above in the project, and if the branch is protected, a role '
          'that\'s allowed to push to it (Maintainer unless you\'ve changed '
          'it).',
      _ => 'The token can read $repo but not write to it. On GitHub, edit '
          'the token and set Contents to "Read and write".',
    });
  }
  return access;
}

/// Advice for a token the host turned away, or null for anything else.
TokenProblem? _tokenProblem(RepoRef repo, RemoteException e) {
  final host = repo.host.kind;
  return switch ((host, e.statusCode)) {
    (_, 401) => TokenProblem('${host.label} rejected the token. Copy it '
        'again, or create a new one.'),
    (HostKind.gitlab, 403) => TokenProblem('GitLab refused the token for '
        '$repo: ${e.message}. It needs the api scope.'),
    (HostKind.gitlab, 404) => TokenProblem('The token can\'t see $repo. '
        'Check the name and the server, and that the token\'s account is a '
        'member of the project.'),
    (_, 404) => TokenProblem('The token can\'t see $repo. Check the name, '
        'and on GitHub edit the token: under Repository access, choose '
        '"Only select repositories" and add $repo.'),
    _ => null,
  };
}

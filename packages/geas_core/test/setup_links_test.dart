import 'package:geas_core/geas_core.dart';
import 'package:geas_core/testing.dart';
import 'package:test/test.dart';

const _repo = RepoRef('drl', 'geas-data');

class _RejectingClient extends FakeRemote {
  _RejectingClient(this.statusCode, {RepoRef repo = _repo}) : super(repo: repo);

  final int statusCode;

  @override
  Future<RepoAccess> checkAccess() async =>
      throw RemoteException(statusCode, 'nope');
}

void main() {
  test('the token form is filled in for this device and repo', () {
    final url = newTokenUrl(_repo, 'mac', const LocalDate(2026, 11, 9));
    expect(url.path, '/settings/personal-access-tokens/new');
    expect(url.queryParameters, {
      'name': 'Geas mac 2026-11-09',
      'description': startsWith('Lets Geas on mac sync tasks with drl/'),
      'target_name': 'drl',
      'expires_in': '366',
      'contents': 'write',
    });
  });

  test('the repo form makes a private repo', () {
    expect(newRepoUrl(_repo).queryParameters, {
      'owner': 'drl',
      'name': 'geas-data',
      'visibility': 'private',
      'description': dataRepoDescription,
    });
  });

  group('GitLab', () {
    final hosted = RepoRef.parse('team/sub/geas-data', host: Host.gitlab);
    final own = RepoRef.parse('drl/geas-data',
        host: Host.parse('gitlab', 'https://git.example.com/gitlab'));

    test('the token form has the name and the api scope', () {
      final url = newTokenUrl(hosted, 'mac', const LocalDate(2026, 11, 9));
      expect(url.host, 'gitlab.com');
      expect(url.path, '/-/user_settings/personal_access_tokens');
      expect(url.queryParameters, {
        'name': 'Geas mac 2026-11-09',
        'description': contains('team/sub/geas-data'),
        'scopes': 'api',
      });
      expect(
        '${newTokenUrl(own, 'mac', const LocalDate(2026, 11, 9))}',
        startsWith('https://git.example.com/gitlab/-/user_settings/'
            'personal_access_tokens?'),
      );
    });

    test('the project form can\'t be filled in, so the advice says what to',
        () {
      expect('${newRepoUrl(hosted)}',
          'https://gitlab.com/projects/new#blank_project');
      expect('${newRepoUrl(own)}',
          'https://git.example.com/gitlab/projects/new#blank_project');
      expect(newRepoAdvice(hosted),
          contains('Name the project geas-data, put it under team/sub'));
      expect(newRepoAdvice(_repo), contains('The form is filled in'));
    });

    test('the steps and the token list are the host\'s', () {
      expect(tokenFormIntro(Host.gitlab), contains('api'));
      expect(tokenFormIntro(Host.github), contains('Contents'));
      expect(tokenFormSteps(hosted).last, contains('Create token'));
      expect(tokenFormSteps(_repo).first, contains('pick drl/geas-data'));
      expect('${tokensUrl(Host.gitlab)}',
          'https://gitlab.com/-/user_settings/personal_access_tokens');
      expect('${tokensUrl(Host.github)}',
          'https://github.com/settings/personal-access-tokens');
    });

    Future<String> advice(int status) async {
      try {
        await checkTokenAccess(_RejectingClient(status, repo: hosted));
      } on TokenProblem catch (e) {
        return e.message;
      }
      return '';
    }

    test('advice for a token GitLab turns away', () async {
      expect(await advice(401), startsWith('GitLab rejected the token'));
      expect(await advice(403), contains('It needs the api scope'));
      expect(await advice(404), contains('member of the project'));
    });

    test('advice for a token that can read but not push', () async {
      final client = FakeRemote(repo: hosted)
        ..access = const RepoAccess(canWrite: false);
      await expectLater(
        checkTokenAccess(client),
        throwsA(isA<TokenProblem>()
            .having((e) => e.message, 'message', contains('Developer role'))),
      );
    });
  });

  group('checkTokenAccess', () {
    test('passes a token that can push', () async {
      final access = await checkTokenAccess(FakeRemote(repo: _repo));
      expect(access.canWrite, isTrue);
    });

    Matcher problem(String text) => throwsA(
          isA<TokenProblem>()
              .having((p) => p.message, 'message', contains(text)),
        );

    test('advises on a read-only token', () {
      final client = FakeRemote(repo: _repo)
        ..access = const RepoAccess(canWrite: false);
      expect(checkTokenAccess(client), problem('"Read and write"'));
    });

    test('advises on a token that can\'t see the repo', () {
      final client = FakeRemote(repo: _repo)..access = null;
      expect(checkTokenAccess(client), problem('"Only select repositories"'));
    });

    test('advises on a rejected token', () {
      expect(checkTokenAccess(_RejectingClient(401)), problem('rejected'));
    });

    test('passes other errors through', () {
      expect(
        checkTokenAccess(_RejectingClient(500)),
        throwsA(isA<RemoteException>()),
      );
    });
  });
}

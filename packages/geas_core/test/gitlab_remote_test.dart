import 'dart:convert';

import 'package:geas_core/geas_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _repo = RepoRef.parse('team/sub/geas-data', host: Host.gitlab);
const _api = 'https://gitlab.com/api/v4/projects/team%2Fsub%2Fgeas-data';

GitLabRemote _client(MockClientHandler handler, {RepoRef? repo}) =>
    GitLabRemote(repo ?? _repo, token: 'tok', httpClient: MockClient(handler));

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

final _notFound = _json({'message': '404 Not Found'}, 404);

void main() {
  test('names the project by its escaped path and sends the token', () async {
    late http.Request seen;
    final client = _client((request) async {
      seen = request;
      return http.Response('format: 1\n', 200);
    });

    expect(utf8.decode((await client.readFile('geas.yaml'))!), 'format: 1\n');
    expect('${seen.url}', '$_api/repository/files/geas.yaml/raw?ref=main');
    expect(seen.headers['PRIVATE-TOKEN'], 'tok');
  });

  test('a self-hosted server is reached at its own address', () async {
    late http.Request seen;
    final own = RepoRef.parse('drl/geas-data',
        host: Host.parse('gitlab', 'https://git.example.com:8443/gitlab'));
    final client = _client((request) async {
      seen = request;
      return _json({
        'commit': {'id': 'c1'}
      });
    }, repo: own);

    expect(await client.branchHead(), 'c1');
    expect(
      '${seen.url}',
      'https://git.example.com:8443/gitlab/api/v4/projects/drl%2Fgeas-data'
          '/repository/branches/main',
    );
  });

  group('readFile', () {
    test('escapes a path with folders', () async {
      late http.Request seen;
      final client = _client((request) async {
        seen = request;
        return http.Response('x', 200);
      });
      await client.readFile('tasks/a.md');
      expect(seen.url.toString(),
          '$_api/repository/files/tasks%2Fa.md/raw?ref=main');
    });

    test('is null for a missing file, or an empty repo', () async {
      final client = _client((request) async =>
          request.url.path.contains('/repository/')
              ? _notFound
              : _json({'id': 1}));
      expect(await client.readFile('geas.yaml'), isNull);
    });

    test('throws when the project itself is not found', () async {
      final client = _client((_) async => _notFound);
      await expectLater(
        client.readFile('geas.yaml'),
        throwsA(isA<RemoteException>()
            .having((e) => e.statusCode, 'status', 404)
            .having((e) => e.message, 'message',
                contains('gitlab.com/team/sub/geas-data'))),
      );
    });
  });

  group('createFile', () {
    test('posts the content to the branch', () async {
      late http.Request seen;
      final client = _client((request) async {
        seen = request;
        return _json({'file_path': 'geas.yaml', 'branch': 'main'}, 201);
      });
      await client.createFile('geas.yaml', utf8.encode('format: 1\n'),
          message: 'geas init');
      expect(seen.method, 'POST');
      expect('${seen.url}', '$_api/repository/files/geas.yaml');
      expect(jsonDecode(seen.body), {
        'branch': 'main',
        'commit_message': 'geas init',
        'content': base64Encode(utf8.encode('format: 1\n')),
        'encoding': 'base64',
      });
    });

    test('says so when the file is already there', () async {
      final client = _client((_) async =>
          _json({'message': 'A file with this name already exists'}, 400));
      await expectLater(
        client.createFile('geas.yaml', [], message: 'geas init'),
        throwsA(isA<FileExistsException>()),
      );
    });

    test('throws on any other rejection', () async {
      final client = _client((_) async => _json({'message': 'Forbidden'}, 403));
      await expectLater(
        client.createFile('geas.yaml', [], message: 'geas init'),
        throwsA(
            isA<RemoteException>().having((e) => e.statusCode, 'status', 403)),
      );
    });
  });

  group('branchHead', () {
    test('is null in an empty repo', () async {
      final client = _client((request) async =>
          request.url.path.contains('/repository/')
              ? _json({'message': '404 Branch Not Found'}, 404)
              : _json({'id': 1}));
      expect(await client.branchHead(), isNull);
    });

    test('throws when the project is missing', () async {
      final client = _client((_) async => _notFound);
      await expectLater(client.branchHead(), throwsA(isA<RemoteException>()));
    });
  });

  group('readTree', () {
    test('lists the files at a commit, following each next page', () async {
      final asked = <Uri>[];
      final client = _client((request) async {
        asked.add(request.url);
        if (request.url.queryParameters['page_token'] == null) {
          return http.Response(
            jsonEncode([
              {'id': 'd1', 'type': 'tree', 'path': 'tasks'},
              {'id': 'b1', 'type': 'blob', 'path': 'tasks/a.md'},
            ]),
            200,
            headers: {
              'link': '<$_api/repository/tree?ref=c1&recursive=true'
                  '&per_page=100&pagination=keyset&page_token=b1>; rel="next"',
            },
          );
        }
        return _json([
          {'id': 'b2', 'type': 'blob', 'path': 'geas.yaml'},
        ]);
      });

      expect(
          await client.readTree('c1'), {'tasks/a.md': 'b1', 'geas.yaml': 'b2'});
      expect(asked, hasLength(2));
      expect(asked.first.path, endsWith('/repository/tree'));
      expect(asked.first.queryParameters, {
        'ref': 'c1',
        'recursive': 'true',
        'per_page': '100',
        'pagination': 'keyset',
      });
      expect(asked.last.queryParameters['page_token'], 'b1');
    });

    test('nextPage reads a Link header', () {
      expect(nextPage(null), isNull);
      expect(nextPage('<https://x/y?page=1>; rel="first"'), isNull);
      expect(
        '${nextPage('<https://x/y?page=1>; rel="first", '
            '<https://x/y?page_token=z>; rel="next"')}',
        'https://x/y?page_token=z',
      );
    });
  });

  test('readBlob fetches raw bytes by SHA', () async {
    late http.Request seen;
    final client = _client((request) async {
      seen = request;
      return http.Response('format: 1\n', 200);
    });
    expect(utf8.decode(await client.readBlob('b1')), 'format: 1\n');
    expect('${seen.url}', '$_api/repository/blobs/b1/raw');
  });

  group('push', () {
    test('is one commit whose changes are checked against the head merged',
        () async {
      late http.Request seen;
      final client = _client((request) async {
        seen = request;
        return _json({
          'id': 'new',
          'parent_ids': ['head'],
        }, 201);
      });

      final commit = await client.push(
        head: 'head',
        message: 'sync(mac): 1 updated, 1 added, 1 removed',
        added: {'tasks/a.md': utf8.encode('new')},
        updated: {'tasks/b.md': utf8.encode('changed')},
        removed: {'tasks/gone.md'},
      );
      expect(commit, 'new');
      expect(seen.method, 'POST');
      expect('${seen.url}', '$_api/repository/commits');
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(seen.body), {
        'branch': 'main',
        'commit_message': 'sync(mac): 1 updated, 1 added, 1 removed',
        'actions': [
          {
            'action': 'create',
            'file_path': 'tasks/a.md',
            'content': base64Encode(utf8.encode('new')),
            'encoding': 'base64',
          },
          {
            'action': 'update',
            'file_path': 'tasks/b.md',
            'content': base64Encode(utf8.encode('changed')),
            'encoding': 'base64',
            'last_commit_id': 'head',
          },
          {
            'action': 'delete',
            'file_path': 'tasks/gone.md',
            'last_commit_id': 'head',
          },
        ],
      });
    });

    test('reports the head it merged when it lands on another commit',
        () async {
      final client = _client((_) async => _json({
            'id': 'new',
            'parent_ids': ['someone-elses'],
          }, 201));
      expect(
        await client.push(
            head: 'head', message: 'm', added: {'a.md': utf8.encode('x')}),
        'head',
      );
    });

    for (final message in [
      'The file has changed since you started editing it: tasks/b.md',
      'A file with this name already exists',
      'A file with this name doesn\'t exist',
    ]) {
      test('reports a lost race: $message', () async {
        final client = _client((_) async => _json({'message': message}, 400));
        await expectLater(
          client.push(
              head: 'head', message: 'm', updated: {'b.md': utf8.encode('x')}),
          throwsA(isA<NotFastForwardException>()),
        );
      });
    }

    test('passes any other refusal on', () async {
      final client = _client((_) async => _json(
          {'message': 'You are not allowed to push into this branch'}, 403));
      await expectLater(
        client.push(
            head: 'head', message: 'm', updated: {'b.md': utf8.encode('x')}),
        throwsA(isA<RemoteException>()
            .having((e) => e.statusCode, 'status', 403)
            .having((e) => e, 'kind', isNot(isA<NotFastForwardException>()))),
      );
    });
  });

  group('checkAccess', () {
    /// Answers the project, the branch and the token's own details.
    GitLabRemote answering({
      Object? project = const {
        'permissions': {
          'project_access': {'access_level': 40},
          'group_access': null,
        },
      },
      http.Response? branch,
      http.Response? self,
    }) =>
        _client((request) async {
          final path = request.url.path;
          if (path.endsWith('/personal_access_tokens/self')) {
            return self ?? _json({'expires_at': '2027-11-10'});
          }
          if (path.contains('/repository/branches/')) {
            return branch ?? _json({'name': 'main', 'can_push': true});
          }
          return project == null ? _notFound : _json(project);
        });

    test('reads whether the branch can be pushed to, and the expiry', () async {
      final access = await answering().checkAccess();
      expect(access.canWrite, isTrue);
      expect(access.tokenExpires, DateTime.utc(2027, 11, 10));
    });

    test('a protected branch the token can\'t push to is read only', () async {
      final access = await answering(
        branch: _json({'name': 'main', 'can_push': false}),
      ).checkAccess();
      expect(access.canWrite, isFalse);
    });

    test('an empty repo goes by the role: Developer or above', () async {
      Future<bool> canWrite(Object permissions) async => (await answering(
            project: {'permissions': permissions},
            branch: _notFound,
          ).checkAccess())
              .canWrite;

      expect(
          await canWrite({
            'project_access': {'access_level': 30}
          }),
          isTrue);
      expect(
          await canWrite({
            'project_access': null,
            'group_access': {'access_level': 50},
          }),
          isTrue);
      expect(
          await canWrite({
            'project_access': {'access_level': 20}
          }),
          isFalse);
      expect(await canWrite(const <String, Object?>{}), isFalse);
    });

    test(
        'a token that never expires, or whose expiry GitLab keeps to '
        'itself, has none', () async {
      expect(
        (await answering(self: _json({'expires_at': null})).checkAccess())
            .tokenExpires,
        isNull,
      );
      expect(
        (await answering(self: _json({'message': 'bad'}, 400)).checkAccess())
            .tokenExpires,
        isNull,
      );
    });

    test('a project the token can\'t see is a 404', () async {
      await expectLater(
        answering(project: null).checkAccess(),
        throwsA(
            isA<RemoteException>().having((e) => e.statusCode, 'status', 404)),
      );
    });

    test('a rejected token is a 401 with GitLab\'s words', () async {
      final client =
          _client((_) async => _json({'message': '401 Unauthorized'}, 401));
      await expectLater(
        client.checkAccess(),
        throwsA(isA<RemoteException>()
            .having((e) => e.statusCode, 'status', 401)
            .having((e) => e.message, 'message', '401 Unauthorized')),
      );
    });
  });

  test('openRemote picks the client for the repo\'s host', () {
    expect(openRemote(const RepoRef('drl', 'geas-data'), 't'),
        isA<GitHubRemote>());
    expect(openRemote(_repo, 't'), isA<GitLabRemote>());
    expect(() => openRemote(RepoRef.local, 't'), throwsStateError);
  });
}

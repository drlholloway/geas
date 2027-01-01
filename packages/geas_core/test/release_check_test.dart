import 'dart:convert';

import 'package:geas_core/geas_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

Release _release(String version) =>
    Release(version, Uri.parse('https://github.com/x'));

void main() {
  test('a release is newer by its numbers, not its text', () {
    expect(_release('0.8.2').isNewerThan('0.8.1'), isTrue);
    expect(_release('0.10.0').isNewerThan('0.9.9'), isTrue);
    expect(_release('1.0.0').isNewerThan('0.99.99'), isTrue);
    expect(_release('0.8.1').isNewerThan('0.8.1'), isFalse);
    expect(_release('0.8.0').isNewerThan('0.8.1'), isFalse);
    // A build number or a tag's v doesn't count.
    expect(_release('0.8.1').isNewerThan('0.8.1+9'), isFalse);
    expect(_release('v0.8.2').isNewerThan('0.8.1+9'), isTrue);
  });

  test('a version that can\'t be read is never newer, nor older', () {
    expect(_release('0.8.2').isNewerThan(''), isFalse);
    expect(_release('nightly').isNewerThan('0.8.1'), isFalse);
    expect('${_release('0.8.2')}', '0.8.2');
  });

  group('latestRelease', () {
    test('asks GitHub for the latest, with no token', () async {
      late http.Request seen;
      final release = await fetchLatestRelease(MockClient((request) async {
        seen = request;
        return http.Response(
          jsonEncode({
            'tag_name': 'v0.8.2',
            'html_url':
                'https://github.com/drlholloway/geas/releases/tag/v0.8.2',
          }),
          200,
        );
      }));
      expect('${seen.url}',
          'https://api.github.com/repos/drlholloway/geas/releases/latest');
      expect(seen.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')));
      expect(release!.version, '0.8.2');
      expect('${release.page}',
          'https://github.com/drlholloway/geas/releases/tag/v0.8.2');
    });

    Future<Release?> answered(Object body, [int status = 200]) =>
        fetchLatestRelease(MockClient((_) async =>
            http.Response(body is String ? body : jsonEncode(body), status)));

    test('is null for an answer it can\'t use', () async {
      expect(await answered({'message': 'Not Found'}, 404), isNull);
      expect(await answered({'message': 'rate limit'}, 403), isNull);
      expect(await answered('<html>'), isNull);
      expect(await answered([1]), isNull);
      expect(await answered({'tag_name': 'v0.8.2'}), isNull);
      expect(
        await answered(
            {'tag_name': 'latest', 'html_url': 'https://github.com/x'}),
        isNull,
      );
    });

    test('only ever links to GitHub', () async {
      expect(
        await answered(
            {'tag_name': 'v9.0.0', 'html_url': 'https://example.com/get'}),
        isNull,
      );
      expect(
        await answered(
            {'tag_name': 'v9.0.0', 'html_url': 'http://github.com/x'}),
        isNull,
      );
    });

    test('passes on a failure to reach GitHub', () async {
      await expectLater(
        fetchLatestRelease(
            MockClient((_) async => throw http.ClientException('offline'))),
        throwsA(isA<http.ClientException>()),
      );
    });
  });
}

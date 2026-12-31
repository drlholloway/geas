import 'dart:convert';

import 'package:geas_core/geas_core.dart';
import 'package:geas_core/testing.dart';
import 'package:test/test.dart';

void main() {
  group('Host', () {
    test('is github.com unless the config says otherwise', () {
      expect(Host.parse(null), Host.github);
      expect(Host.parse('gitlab'), Host.gitlab);
      expect(Host.parse('local'), Host.local);
      expect(() => Host.parse('bitbucket'), throwsFormatException);
    });

    test('a self-hosted server keeps its address', () {
      final host = Host.parse('gitlab', 'https://git.example.com/');
      expect(host.address, Uri.parse('https://git.example.com'));
      expect(host.domain, 'git.example.com');
      expect('${host.page('/a/b')}', 'https://git.example.com/a/b');

      // No scheme means https; a port and a path the server is under stay.
      final under = Host.parse('gitlab', 'git.example.com:8443/gitlab/');
      expect('${under.address}', 'https://git.example.com:8443/gitlab');
      expect(under.domain, 'git.example.com:8443');
      expect(
          '${under.page('/a/b')}', 'https://git.example.com:8443/gitlab/a/b');

      // The public site's own address is the public site.
      expect(Host.parse('gitlab', 'https://gitlab.com'), Host.gitlab);
      expect(() => Host.parse('gitlab', 'https://'), throwsFormatException);
    });
  });

  group('RepoRef', () {
    test('on github.com reads as before there were other hosts', () {
      const repo = RepoRef('drl', 'geas-data');
      expect('$repo', 'drl/geas-data');
      expect(repo.tokenKey, 'drl/geas-data');
      expect(repo.storePath, ['drl', 'geas-data']);
      expect('${repo.web}', 'https://github.com/drl/geas-data');
      expect(repo.isLocal, isFalse);
    });

    test('on GitLab names its host, and its owner can be groups deep', () {
      final repo = RepoRef.parse('team/personal/geas-data', host: Host.gitlab);
      expect(repo.owner, 'team/personal');
      expect(repo.name, 'geas-data');
      expect('$repo', 'gitlab.com/team/personal/geas-data');
      expect(repo.tokenKey, 'gitlab.com/team/personal/geas-data');
      expect(repo.storePath, ['gitlab.com', 'team', 'personal', 'geas-data']);
      expect('${repo.web}', 'https://gitlab.com/team/personal/geas-data');
      expect(repo, isNot(const RepoRef('team/personal', 'geas-data')));
      expect(() => RepoRef.parse('a/b/c'), throwsFormatException);

      final own = RepoRef.parse('drl/geas-data',
          host: Host.parse('gitlab', 'git.example.com:8443'));
      expect('$own', 'git.example.com:8443/drl/geas-data');
      expect(own.storePath, ['git.example.com_8443', 'drl', 'geas-data']);
    });

    test('a device that keeps its data to itself has no repo', () {
      expect(RepoRef.local.isLocal, isTrue);
      expect('${RepoRef.local}', 'this device');
      expect(RepoRef.local.storePath, ['_local']);
    });
  });

  group('moveLocalData', () {
    test('moves every file into the repo\'s copy', () async {
      final device = MemoryStore(), copy = MemoryStore();
      await device.working.write('tasks/a.md', utf8.encode('mine'));
      await device.working.write('lists/home.yaml', utf8.encode('mine'));
      await copy.working.write('tasks/b.md', utf8.encode('theirs'));

      expect(await moveLocalData(device.working, copy.working), 2);
      expect(device.working.files, isEmpty);
      expect(copy.working.files.keys,
          unorderedEquals(['tasks/a.md', 'tasks/b.md', 'lists/home.yaml']));
    });

    test(
        'this device\'s version of a shared file goes in as an edit, but '
        'geas.yaml is the repo\'s', () async {
      final device = MemoryStore(), copy = MemoryStore();
      await device.working.write('lists/home.yaml', utf8.encode('mine'));
      await device.working.write(repoConfigPath, utf8.encode('format: 1\n'));
      await copy.working.write('lists/home.yaml', utf8.encode('theirs'));
      await copy.working
          .write(repoConfigPath, utf8.encode('format: 1\nwarn_days: 5\n'));

      expect(await moveLocalData(device.working, copy.working), 1);
      expect(utf8.decode(copy.working.files['lists/home.yaml']!), 'mine');
      expect(utf8.decode(copy.working.files[repoConfigPath]!),
          'format: 1\nwarn_days: 5\n');
      expect(device.working.files, isEmpty);
    });
  });
}

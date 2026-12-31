import 'dart:io';

import 'package:geas_core/geas_core.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// The CLI's settings, `config.yaml` in the config directory:
///
/// ```yaml
/// repo: drlholloway/geas-data
/// device: mac
/// token_expires: 2027-11-10T16:00:00Z
/// ```
///
/// A repo that isn't on github.com also has `host` (`gitlab`) and, for a
/// self-hosted server, `url`. A device that keeps its tasks to itself has
/// `host: local` and no `repo`.
class CliConfig {
  const CliConfig({
    required this.repo,
    required this.device,
    this.tokenExpires,
  });

  /// The data repo, or [RepoRef.local] for a device that doesn't sync.
  final RepoRef repo;

  /// Names this device in sync commits.
  final String device;

  /// When the stored token expires, if known, for reminders.
  final DateTime? tokenExpires;

  static String path(String configDir) => p.join(configDir, 'config.yaml');

  /// The saved config, or null if `geas init` hasn't run.
  static Future<CliConfig?> load(String configDir) async {
    final file = File(path(configDir));
    if (!await file.exists()) return null;
    final yaml = loadYaml(await file.readAsString());
    if (yaml is! YamlMap) throw FormatException('${file.path} is not a map.');
    final host = Host.parse(
      yaml['host'] is String ? yaml['host'] as String : null,
      yaml['url'] is String ? yaml['url'] as String : null,
    );
    if (!host.isLocal && yaml['repo'] is! String) {
      throw FormatException('${file.path} has no "repo".');
    }
    return CliConfig(
      repo: host.isLocal
          ? RepoRef.local
          : RepoRef.parse(yaml['repo'] as String, host: host),
      device: yaml['device'] is String ? yaml['device'] as String : 'cli',
      tokenExpires: yaml['token_expires'] is String
          ? DateTime.tryParse(yaml['token_expires'] as String)?.toUtc()
          : null,
    );
  }

  Future<void> save(String configDir) async {
    await Directory(configDir).create(recursive: true);
    await File(path(configDir)).writeAsString(
      '${repo.isLocal ? '' : 'repo: ${repo.path}\n'}'
      '${repo.host == Host.github ? '' : 'host: ${repo.host.kind.name}\n'}'
      '${repo.host.address == null ? '' : 'url: ${repo.host.address}\n'}'
      'device: ${_quoteIfNeeded(device)}\n'
      '${tokenExpires == null ? '' : 'token_expires: '
          '${tokenExpires!.toUtc().toIso8601String().substring(0, 19)}Z\n'}',
    );
  }
}

String _quoteIfNeeded(String value) =>
    RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(value)
        ? value
        : '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

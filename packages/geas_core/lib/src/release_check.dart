import 'dart:convert';

import 'package:http/http.dart' as http;

/// Where Geas's releases are published.
const releasesRepo = 'drlholloway/geas';

/// A published version of Geas.
class Release {
  const Release(this.version, this.page);

  /// Like `0.8.1`, without the tag's `v`.
  final String version;

  /// Its page on GitHub, with the notes and the downloads.
  final Uri page;

  /// Whether this is a later version than [current]. False if either
  /// isn't a version this can read, so a build with no version never
  /// nags.
  bool isNewerThan(String current) {
    final mine = _numbers(version);
    final theirs = _numbers(current);
    if (mine == null || theirs == null) return false;
    for (var i = 0; i < 3; i++) {
      if (mine[i] != theirs[i]) return mine[i] > theirs[i];
    }
    return false;
  }

  @override
  String toString() => version;
}

/// The three numbers of `1.2.3`, with or without a `v`, a `+build` or a
/// `-pre` suffix; null for anything else.
List<int>? _numbers(String version) {
  final match =
      RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:[-+].*)?$').firstMatch(version.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
}

/// The latest release of Geas, asked of GitHub's public API with no token
/// and nothing about this device; null if GitHub has none or its answer
/// can't be read. Drafts and pre-releases are never the latest. Throws
/// what [client] throws when GitHub can't be reached.
Future<Release?> fetchLatestRelease(http.Client client) async {
  final response = await client.get(
    Uri.https('api.github.com', '/repos/$releasesRepo/releases/latest'),
    headers: const {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'geas',
    },
  );
  if (response.statusCode != 200) return null;
  try {
    final body = jsonDecode(response.body);
    if (body is! Map) return null;
    final tag = body['tag_name'];
    final page = body['html_url'];
    if (tag is! String || page is! String || _numbers(tag) == null) {
      return null;
    }
    final url = Uri.tryParse(page);
    if (url == null || url.scheme != 'https' || url.host != 'github.com') {
      return null;
    }
    return Release(tag.replaceFirst(RegExp('^v'), ''), url);
  } on FormatException {
    return null;
  }
}

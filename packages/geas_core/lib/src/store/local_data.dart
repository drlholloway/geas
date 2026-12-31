import '../repo_config.dart';
import 'file_area.dart';

/// Moves what a device kept on its own, in [from], into [to], its working
/// copy of the data repo it is joining, and returns how many files moved.
///
/// A file both have is replaced by this device's, so the next sync sends
/// it as an edit and merges it with the repo's. `geas.yaml` is the repo's
/// to keep.
Future<int> moveLocalData(FileArea from, FileArea to) async {
  final theirs = await to.readAll();
  var moved = 0;
  for (final MapEntry(key: path, value: content)
      in (await from.readAll()).entries) {
    if (path != repoConfigPath || !theirs.containsKey(path)) {
      await to.write(path, content);
      moved++;
    }
    await from.delete(path);
  }
  return moved;
}

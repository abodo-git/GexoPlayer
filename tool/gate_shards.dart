/// Which shards hold a change, as plain Dart with no I/O of its own.
///
/// The gate closes on the shards a change touches instead of all sixteen, so
/// this computation is the guard. It lived in bash first and a Dart test
/// spawned a shell to drive it; on Windows that reported nothing twice - exit
/// 1 with an empty message - which is the worst shape a check can take. So the
/// mapping is a function over data, tested in process, and the shell is a thin
/// wrapper that prints two manifests and calls this.
library;

/// A manifest is a path to content-hash map: the tree as it stands, or as the
/// last complete green run measured it.
typedef Manifest = Map<String, String>;

/// The paths whose content differs between [base] and [current], including
/// files that appeared and files that are gone.
Set<String> changedFiles(Manifest base, Manifest current) {
  final changed = <String>{};
  for (final entry in current.entries) {
    if (base[entry.key] != entry.value) changed.add(entry.key);
  }
  for (final path in base.keys) {
    if (!current.containsKey(path)) changed.add(path);
  }
  return changed;
}

/// The shards that hold [changed], worked out from the partition and from what
/// the tests themselves say: a test holds a file when it imports it (a library,
/// by its package path) or names it (a tool, a workflow, anything driven by
/// path). Nothing here is a list somebody maintains.
///
/// Returns an empty set when nothing holds the change. [docsOnly] says whether
/// that is because every changed file is documentation, which the caller
/// reports as its own outcome rather than as a silent pass.
Set<int> requiredShards({
  required Manifest base,
  required Manifest current,
  required Map<int, List<String>> partition,
  required String? Function(String testPath) readTest,
}) {
  final changed = changedFiles(base, current);
  final required = <int>{};
  for (final path in changed) {
    final owner = shardListing(partition, path);
    if (owner != null) {
      required.add(owner);
      continue;
    }
    final needle = path.startsWith('lib/')
        ? 'package:gexoplayer/${path.substring('lib/'.length)}'
        : path;
    for (final entry in partition.entries) {
      for (final test in entry.value) {
        final body = readTest(test);
        if (body != null && body.contains(needle)) {
          required.add(entry.key);
          break;
        }
      }
    }
  }
  return required;
}

/// The shard whose partition lists [path], or null when no shard does.
int? shardListing(Map<int, List<String>> partition, String path) {
  for (final entry in partition.entries) {
    if (entry.value.contains(path)) return entry.key;
  }
  return null;
}

/// Whether every changed file is a markdown file, which no test covers.
bool docsOnly(Manifest base, Manifest current) {
  final changed = changedFiles(base, current);
  if (changed.isEmpty) return false;
  return changed.every((path) => path.endsWith('.md'));
}

/// Reads a manifest written as "hash path" lines, the form the shell prints.
Manifest parseManifest(String text) {
  final out = <String, String>{};
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final space = trimmed.indexOf(' ');
    if (space <= 0) continue;
    out[trimmed.substring(space + 1)] = trimmed.substring(0, space);
  }
  return out;
}

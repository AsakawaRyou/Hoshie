part of 'main.dart';

// A digest can become live again. Never reuse a retired physical name,
// even if another device uploads exactly the same bytes during collection.
class CloudObjects {
  final CloudMap names;
  final Set<String> retired;
  final bool legacy;
  CloudObjects._(this.names, this.retired, {this.legacy = false});

  factory CloudObjects.read(Map? doc) {
    if (doc == null) return CloudObjects._({}, {});
    final modern = doc['format'] == cloudIndexFormat;
    final live = {
      ..._strings(doc['index']).values,
      ...List<String>.from(doc['media'] as List? ?? const []),
    };
    requireBackup(live.every(_digestName.hasMatch));
    if (!modern) {
      return CloudObjects._({for (final h in live) h: h}, {}, legacy: true);
    }
    final names = _strings(doc['objects']);
    final retired = Set<String>.from(doc['retired'] as List);
    final used = names.values.toSet();
    requireBackup(
      doc['media'] is List &&
          names.length == live.length &&
          used.length == live.length &&
          live.every(
            (h) => names[h] == h || _identity.hasMatch(names[h] ?? ''),
          ) &&
          retired.every(
            (id) =>
                !used.contains(id) &&
                (_identity.hasMatch(id) || _digestName.hasMatch(id)),
          ),
    );
    return CloudObjects._(names, retired);
  }

  CloudObjects advance(Set<String> live) {
    final next = {for (final h in live) h: names[h] ?? cloudNonce()};
    return CloudObjects._(next, {
      ...retired,
      for (final e in names.entries)
        if (!live.contains(e.key)) e.value,
    });
  }

  Map<String, Object> get fields => {
    'objects': names,
    'retired': retired.toList(),
  };
}

// A lost response or a crash can leave already deleted names in the queue.
// DELETE is idempotent. A failed cleanup must never roll back a published sync.
Future<void> collectCloudObjects(
  ReclaimableStorage remote,
  List<int> published,
  bool compatible,
) async {
  try {
    final head = await remote.read(_indexName);
    if (head == null || cloudHash(head.bytes) != cloudHash(published)) return;
    final doc = jsonDecode(utf8.decode(head.bytes)) as Map;
    if (doc['format'] != cloudIndexFormat) return;
    final objects = CloudObjects.read(doc);
    final pending = objects.retired;
    if (pending.isEmpty) return;
    for (final id in pending.take(64).toList()) {
      await remote.deleteObject(id);
      pending.remove(id);
    }
    doc['retired'] = pending.toList();
    await publishCloudIndex(
      remote,
      _indexName,
      head,
      utf8.encode(jsonEncode(doc)),
      compatible,
    );
  } catch (_) {
    // Keep the published queue for the next successful sync.
  }
}

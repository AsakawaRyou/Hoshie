import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

class WindowsFont {
  const WindowsFont._(this.path, this.family);
  static const system = WindowsFont._(null, null);
  final String? path;
  final String? family;

  static const _types = XTypeGroup(
    label: 'TrueType / OpenType',
    extensions: ['ttf', 'otf', 'ttc'],
  );
  static final _loaded = <String>{};

  static Future<WindowsFont?> pick() async {
    final choice = await openFile(acceptedTypeGroups: const [_types]);
    return choice == null ? null : await load(File(choice.path));
  }

  static Future<WindowsFont> load(File file) async {
    final extension = p.extension(file.path).toLowerCase();
    if (extension.isEmpty ||
        !_types.extensions!.contains(extension.substring(1))) {
      throw const FormatException('Unsupported font extension');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 16) throw const FormatException('Truncated font');
    final data = bytes.buffer.asByteData();
    // A TrueType collection uses absolute offsets into the same file.
    final offset = data.getUint32(0) == 0x74746366 ? data.getUint32(12) : 0;
    final signature = data.getUint32(offset);
    if (!const {0x00010000, 0x4f54544f, 0x74727565}.contains(signature)) {
      throw const FormatException('Invalid font');
    }
    final count = data.getUint16(offset + 4);
    var hasCmap = false;
    for (var i = 0; i < count; i++) {
      final entry = offset + 12 + i * 16;
      if (data.getUint32(entry + 8) + data.getUint32(entry + 12) >
          bytes.length) {
        throw const FormatException('Invalid font table');
      }
      if (data.getUint32(entry) == 0x636d6170) hasCmap = true;
    }
    if (!hasCmap) throw const FormatException('Missing character map');
    final family = 'Hoshie-${sha256.convert(bytes)}';
    if (!_loaded.contains(family)) {
      await ui.loadFontFromList(bytes, fontFamily: family);
      _loaded.add(family);
    }
    return WindowsFont._(file.path, family);
  }

  // Stored beside SQLite, outside synchronized and exported data.
  static File _preference(Directory root) =>
      File(p.join(root.path, 'windows-font.txt'));

  static Future<WindowsFont> restore(Directory root) async {
    try {
      final pref = _preference(root);
      if (await pref.exists()) {
        return await load(File(await pref.readAsString()));
      }
    } catch (_) {
      // A moved or unreadable font must never prevent startup.
    }
    return system;
  }

  Future<void> save(Directory root) async {
    final pref = _preference(root);
    if (path == null) {
      if (await pref.exists()) await pref.delete();
      return;
    }
    final temp = File('${pref.path}.tmp');
    await temp.writeAsString(path!, flush: true);
    await temp.rename(pref.path);
  }
}

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show createDatabaseFactoryFfi;
import 'package:sqlite3/open.dart';

import 'windows_font.dart';

// Switch only before SQLite opens. A pending choice never redirects a live
// connection or a sync operation to a different image directory.
class WindowsStorageChoice {
  final Directory roaming, portable;
  WindowsFont font = WindowsFont.system;
  WindowsStorageChoice(this.roaming, this.portable);
  bool inProgram = false;
  bool? pending;
  bool failed = false;
  Directory get current => inProgram ? portable : roaming;
  Directory get fontDirectory => _dir(current, 'database');
  Directory get other => inProgram ? roaming : portable;
  File get _state => File(p.join(roaming.path, 'storage-location.txt'));
  Directory _dir(Directory root, String name) =>
      Directory(p.join(root.path, name));
  static const _parts = ['database', 'images'];

  Future<void> _save(bool active, bool change) async {
    final tmp = File('${_state.path}.tmp');
    await tmp.writeAsString(
      '${active ? "exe" : "roaming"}${change ? "+" : ""}',
      flush: true,
    );
    await tmp.rename(_state.path);
  }

  Future<void> _checkTarget() async {
    await other.create(recursive: true);
    for (final name in _parts) {
      if (await FileSystemEntity.type(
            _dir(other, name).path,
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound) {
        throw FileSystemException(
          'Destination already contains data',
          other.path,
        );
      }
    }
  }

  Future<bool> get hasDatabase =>
      File(p.join(current.path, 'database', 'hoshie.db')).exists();

  Future<Directory> firstDirectory(bool program) async {
    if (program != inProgram) await _checkTarget();
    final target = program ? portable : roaming;
    final folder = await initializeWindowsStorage(target);
    inProgram = program;
    return folder;
  }

  Future<void> select(bool program) async {
    if (program != inProgram) {
      await _checkTarget();
      final probe = await other.createTemp('.hoshie-write-');
      await probe.delete();
    }
    await _save(inProgram, program != inProgram);
    pending = program == inProgram ? null : program;
    failed = false;
  }

  Future<Directory> resolve() async {
    failed = false;
    pending = null;
    await roaming.create(recursive: true);
    if (!await _state.exists()) {
      inProgram =
          !await File(p.join(roaming.path, "database", "hoshie.db")).exists() &&
          await File(p.join(portable.path, 'database', 'hoshie.db')).exists();
      if (inProgram) await _save(true, false);
      return current;
    }
    final value = await _state.readAsString();
    if (!const ['exe', 'exe+', 'roaming', 'roaming+'].contains(value)) {
      throw FormatException('Invalid storage location');
    }
    inProgram = value.startsWith('exe');
    final source = current;
    if (!await hasDatabase) {
      // A new extraction can share the user's location preference without
      // carrying over the previous executable's HoshieData.
      if (inProgram) return source;
      throw FileSystemException('Missing Hoshie database', source.path);
    }
    if (!value.endsWith('+')) return source;
    try {
      await _checkTarget();
      final staging = await other.createTemp('.hoshie-copy-');
      for (final name in _parts) {
        final from = _dir(source, name);
        final to = await _dir(staging, name).create();
        await for (final entry in from.list(
          recursive: true,
          followLinks: false,
        )) {
          final path = p.join(to.path, p.relative(entry.path, from: from.path));
          if (entry is Directory) {
            await Directory(path).create(recursive: true);
          } else if (entry is File) {
            final copied = await entry.copy(path);
            if (await copied.length() != await entry.length()) {
              throw FileSystemException('Incomplete copy', path);
            }
          } else {
            throw FileSystemException('Cannot copy link', entry.path);
          }
        }
      }
      await _checkTarget();
      for (final name in _parts) {
        await _dir(staging, name).rename(_dir(other, name).path);
      }
      await staging.delete();
      await _save(!inProgram, false);
      inProgram = !inProgram;
    } on FileSystemException {
      failed = true;
      await _save(inProgram, false);
      return source;
    }
    // Keep the old files together, outside the live paths, for recovery.
    try {
      final backup = await source.createTemp('Hoshie-backup-');
      for (final name in _parts) {
        await _dir(source, name).rename(_dir(backup, name).path);
      }
    } on FileSystemException {
      // The new location has already been committed. Leave originals in place.
    }
    return current;
  }
}

// Kept beside SQLite so it follows directory switches, outside exported
// snapshots and the data uploaded to the sync provider.
class WindowsCloudSettings {
  final Directory directory;
  WindowsCloudSettings(this.directory);
  File get file => File(p.join(directory.path, 'cloud.dpapi'));
  static const _native = MethodChannel('hoshie/window');
  Future<String?> read() async {
    if (!await file.exists()) return null;
    final clear = await _native.invokeMethod<Uint8List>(
      'unprotectCloud',
      await file.readAsBytes(),
    );
    if (clear == null) {
      throw StateError('Could not open Windows cloud settings');
    }
    return utf8.decode(clear);
  }

  Future<void> write(String value) async {
    final protected = await _native.invokeMethod<Uint8List>(
      'protectCloud',
      utf8.encode(value),
    );
    if (protected == null || protected.isEmpty) {
      throw StateError('Could not protect Windows cloud settings');
    }
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(protected, flush: true);
    await temp.rename(file.path);
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

// SQLite is opened inside sqflite's worker isolate.
void _loadWindowsSQLite() {
  open.overrideFor(
    OperatingSystem.windows,
    () => DynamicLibrary.open('winsqlite3.dll'),
  );
}

Future<Directory> initializeWindowsStorage(Directory root) async {
  final dbDir = await Directory(p.join(root.path, 'database'))
      .create(recursive: true);
  databaseFactory = createDatabaseFactoryFfi(ffiInit: _loadWindowsSQLite);
  await databaseFactory.setDatabasesPath(dbDir.path);
  return Directory(p.join(root.path, 'images')).create(recursive: true);
}

final _image = RegExp(r'^(art|avatar|profile)_[0-9]+\.img$');

void _check(bool ok) {
  if (!ok) throw const FormatException('Invalid Hoshie archive');
}

void writeBackupZip(
  String path,
  Directory work,
  Directory media,
  List<String> files,
) {
  final zip = ZipFileEncoder()..create(path, level: 1);
  try {
    zip.addFileSync(File(p.join(work.path, 'hoshie.json')), 'hoshie.json');
    for (final name in files) {
      _check(_image.hasMatch(name));
      zip.addFileSync(File(p.join(media.path, name)), name);
    }
  } finally {
    zip.closeSync();
  }
}

// Read the central directory directly so duplicate names cannot be collapsed.
// Never extract paths or symlinks supplied by the archive.
void readBackupZip(String path, Directory work) {
  const limit = 1 << 32;
  _check(File(path).lengthSync() <= limit + (64 << 20));
  final input = InputFileStream(path);
  try {
    final zip = ZipDirectory()..read(input, verify: true);
    final entries = zip.fileHeaders;
    _check(entries.isNotEmpty && entries.length <= 50001);
    final seen = <String>{};
    var total = 0;
    for (final entry in entries) {
      final name = entry.filename;
      _check(
        (name == 'hoshie.json' || _image.hasMatch(name)) && seen.add(name),
      );
      final size = entry.uncompressedSize;
      total += size;
      _check(
        size > 0 &&
            total <= limit &&
            (name != 'hoshie.json' || size <= 33554432),
      );
    }
    _check(seen.contains('hoshie.json'));
    for (final entry in entries) {
      final file = entry.file!;
      _check(
        file.filename == entry.filename &&
            file.uncompressedSize == entry.uncompressedSize,
      );
      file.verify = true;
      file.throwOnError = true;
      final output = OutputFileStream(p.join(work.path, entry.filename));
      try {
        file.decompress(output);
        _check(output.length == entry.uncompressedSize);
      } finally {
        output.closeSync();
      }
    }
  } finally {
    input.closeSync();
  }
}

const _zip = XTypeGroup(label: 'ZIP', extensions: ['zip']);
Future<bool> chooseBackup(Directory work, {String? droppedPath}) async {
  final path =
      droppedPath ?? (await openFile(acceptedTypeGroups: const [_zip]))?.path;
  if (path == null) return false;
  _check(p.extension(path).toLowerCase() == '.zip');
  await Isolate.run(() => readBackupZip(path, work));
  return true;
}

Future<bool> saveDocument(String name, void Function(String) write) async {
  final ext = p.extension(name).substring(1);
  final target = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [
      XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
    ],
  );
  if (target == null) return false;
  final path = p.extension(target.path).isEmpty
      ? '${target.path}.$ext'
      : target.path;
  if (p.extension(path).toLowerCase() != '.$ext') throw const FormatException();
  // Finish writing before replacing a previously saved backup.
  final temp = await File(path).parent.createTemp('.hoshie-');
  try {
    final file = File(p.join(temp.path, name));
    await Isolate.run(() => write(file.path));
    await file.rename(path);
  } finally {
    await temp.delete(recursive: true);
  }
  return true;
}

Future<bool> saveBackup(
  Directory work,
  Directory media,
  List<String> files,
  String day,
) => saveDocument(
  'Hoshie-$day.zip',
  (path) => writeBackupZip(path, work, media, files),
);

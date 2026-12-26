import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import 'windows_storage.dart';

typedef ReportTable = Map<String, Object?>;

Future<bool> saveStatistics(
  String name,
  String format,
  List<ReportTable> tables,
) => saveDocument(name, (path) => writeStatistics(path, format, tables));

Iterable<List<Object?>> _rows(ReportTable table) sync* {
  final keys = table['keys'] as List;
  final money = table['money'] as List;
  for (final row in table['rows'] as List) {
    yield [
      for (var i = 0; i < keys.length; i++)
        if (row[i] != null && money.contains(keys[i]))
          (row[i] as int) / 100
        else
          row[i],
    ];
  }
}

final _unsafe = RegExp(r'^[\p{Z}\p{C}\s]*[=+@\-＝＋＠－]|^[\t\r\n]', unicode: true);
String _csv(Object? value) {
  if (value == null) return '';
  if (value is num) {
    return value is double ? value.toStringAsFixed(2) : '$value';
  }
  var text = value.toString();
  if (_unsafe.hasMatch(text)) text = "'$text";
  return '"${text.replaceAll('"', '""')}"';
}

void writeStatistics(String path, String format, List<ReportTable> tables) {
  final file = File(path);
  if (format == 'csv') {
    final table = tables.single;
    final csv = StringBuffer('\ufeff');
    void line(List values) => csv.write('${values.map(_csv).join(',')}\r\n');
    line(table['labels'] as List);
    _rows(table).forEach(line);
    file.writeAsStringSync(csv.toString());
  } else if (format == 'json') {
    file.writeAsStringSync(
      jsonEncode({
        'format': 'HoshieStatistics',
        'amountUnit': 'major',
        for (final t in tables)
          t['key'] as String: [
            for (final r in _rows(t)) Map.fromIterables(t['keys'] as List, r),
          ],
      }),
    );
  } else if (format == 'xlsx') {
    _workbook(file, tables);
  } else {
    throw const FormatException();
  }
}

const _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _pkg = 'http://schemas.openxmlformats.org/package/2006';
const _mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
final _invalid = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]');
final _escaped = RegExp(r'_(?=[xX][0-9a-fA-F]{4}_)');
String _xml(Object value) {
  final text = value.toString();
  if (text.length > 32767) throw const FormatException();
  return const HtmlEscape()
      .convert(text.replaceAll(_invalid, '').replaceAll(_escaped, '_x005F_'))
      .replaceAll('\r', '&#13;');
}

void _workbook(File file, List<ReportTable> tables) {
  final zip = ZipFileEncoder()..create(file.path);
  void add(String name, String body) =>
      zip.addArchiveFile(ArchiveFile.string(name, body));
  final types = StringBuffer(
    '<Types xmlns="$_pkg/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/xl/workbook.xml" ContentType="$_mime.sheet.main+xml"/>',
  );
  final links = StringBuffer('<Relationships xmlns="$_pkg/relationships">');
  final book = StringBuffer('<workbook xmlns="$_ns" xmlns:r="$_rel"><sheets>');
  try {
    add(
      '_rels/.rels',
      '<Relationships xmlns="$_pkg/relationships"><Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    );
    for (final (index, t) in tables.indexed) {
      final id = index + 1;
      final target = 'worksheets/sheet$id.xml';
      types.write(
        '<Override PartName="/xl/$target" ContentType="$_mime.worksheet+xml"/>',
      );
      links.write(
        '<Relationship Id="rId$id" Type="$_rel/worksheet" Target="$target"/>',
      );
      book.write(
        '<sheet name="${_xml(t['title']!)}" sheetId="$id" r:id="rId$id"/>',
      );
      add('xl/$target', _sheet(t));
    }
    add('[Content_Types].xml', '$types</Types>');
    add('xl/_rels/workbook.xml.rels', '$links</Relationships>');
    add('xl/workbook.xml', '$book</sheets></workbook>');
  } finally {
    zip.closeSync();
  }
}

String _sheet(ReportTable table) {
  final labels = table['labels'] as List;
  final count = labels.length;
  if (count > 26 || (table['rows'] as List).length > 1048575) {
    throw const FormatException();
  }
  final xml = StringBuffer(
    '<worksheet xmlns="$_ns"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="$count" width="22" customWidth="1"/></cols><sheetData>',
  );
  var n = 0;
  void line(List row) {
    n++;
    xml.write('<row r="$n">');
    for (final (i, v) in row.indexed) {
      if (v == null) continue;
      final cell = '${String.fromCharCode(65 + i)}$n';
      xml.write(
        v is num
            ? '<c r="$cell"><v>$v</v></c>'
            : '<c r="$cell" t="inlineStr"><is><t xml:space="preserve">${_xml(v)}</t></is></c>',
      );
    }
    xml.write('</row>');
  }

  line(labels);
  _rows(table).forEach(line);
  return '$xml</sheetData><autoFilter ref="A1:${String.fromCharCode(64 + count)}$n"/></worksheet>';
}

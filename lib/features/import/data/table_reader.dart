import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// The file could not be used. The message says why, in plain words.
class TableProblem implements Exception {
  const TableProblem(this.message);

  final String message;

  @override
  String toString() => message;
}

class TableLimits {
  const TableLimits._();

  static const int maxCsvBytes = 1024 * 1024;
  static const int maxXlsxBytes = 3 * 1024 * 1024;

  /// Data rows, not counting the header.
  static const int maxRows = 5000;
  static const int maxColumns = 40;

  /// Guards against a small file that unpacks into something huge.
  static const int maxUnzippedBytes = 25 * 1024 * 1024;
}

/// The first row holds the column names, the rest is data.
class RawTable {
  const RawTable({required this.headers, required this.rows, required this.rowNumbers});

  final List<String> headers;

  /// Every row has exactly as many cells as there are headers.
  final List<List<String>> rows;

  /// The row number as the person sees it in the spreadsheet (the header is row 1).
  final List<int> rowNumbers;
}

/// Reads a .xlsx or .csv file into a table of text.
RawTable readTable(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.xlsx')) return _fromGrid(_readXlsx(bytes));
  if (lower.endsWith('.csv') || lower.endsWith('.txt')) return _fromGrid(_readCsv(bytes));
  if (lower.endsWith('.xls')) {
    throw const TableProblem(
        'Old .xls files cannot be read. In Excel choose Save As, then .xlsx or .csv.');
  }
  throw const TableProblem('Use a .xlsx or .csv file.');
}

RawTable _fromGrid(List<List<String>> grid) {
  var headerIndex = -1;
  for (var i = 0; i < grid.length; i++) {
    if (grid[i].any((c) => c.trim().isNotEmpty)) {
      headerIndex = i;
      break;
    }
  }
  if (headerIndex < 0) throw const TableProblem('The file is empty.');

  var width = 0;
  for (final r in grid) {
    if (r.length > width) width = r.length;
  }
  if (width > TableLimits.maxColumns) throw const TableProblem('The file has too many columns.');

  List<String> pad(List<String> r) =>
      [for (var i = 0; i < width; i++) i < r.length ? r[i].trim() : ''];

  final headers = <String>[];
  final first = pad(grid[headerIndex]);
  for (var i = 0; i < first.length; i++) {
    headers.add(first[i].isEmpty ? 'Column ${i + 1}' : first[i]);
  }

  final rows = <List<String>>[];
  final numbers = <int>[];
  for (var i = headerIndex + 1; i < grid.length; i++) {
    if (!grid[i].any((c) => c.trim().isNotEmpty)) continue;
    rows.add(pad(grid[i]));
    numbers.add(i + 1);
  }
  if (rows.isEmpty) throw const TableProblem('The file has no data rows.');
  if (rows.length > TableLimits.maxRows) {
    throw const TableProblem('The file has more than 5,000 rows. Split it into smaller files.');
  }
  return RawTable(headers: headers, rows: rows, rowNumbers: numbers);
}

// ---------------------------------------------------------------------- CSV

List<List<String>> _readCsv(Uint8List bytes) {
  if (bytes.length > TableLimits.maxCsvBytes) throw const TableProblem('The file is larger than 1 MB.');
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    // Some programs save CSV in an older single-byte format.
    text = latin1.decode(bytes);
  }
  if (text.startsWith('\uFEFF')) text = text.substring(1);

  final delimiter = _delimiter(text);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == delimiter) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else if (ch == '\r') {
      if (!(i + 1 < text.length && text[i + 1] == '\n')) endRow();
    } else {
      cell.write(ch);
    }
    if (rows.length > TableLimits.maxRows + 2000) {
      throw const TableProblem('The file has more than 5,000 rows. Split it into smaller files.');
    }
  }
  if (quoted) throw const TableProblem('A quoted value is not closed.');
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

String _delimiter(String text) {
  var line = '';
  for (final l in text.split('\n')) {
    if (l.trim().isNotEmpty) {
      line = l;
      break;
    }
  }
  var best = ',';
  var bestCount = 0;
  for (final d in const [',', ';', '\t']) {
    final n = d.allMatches(line).length;
    if (n > bestCount) {
      best = d;
      bestCount = n;
    }
  }
  return best;
}

// --------------------------------------------------------------------- XLSX

List<List<String>> _readXlsx(Uint8List bytes) {
  try {
    return _readXlsxUnchecked(bytes);
  } on TableProblem {
    rethrow;
  } catch (_) {
    throw const TableProblem('This .xlsx file could not be read. Try saving it again as .xlsx or .csv.');
  }
}

String? _entry(Archive zip, String name) {
  for (final f in zip.files) {
    if (f.isFile && f.name == name) {
      return utf8.decode(f.content as List<int>, allowMalformed: true);
    }
  }
  return null;
}

String? _attrLocal(XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

List<List<String>> _readXlsxUnchecked(Uint8List bytes) {
  if (bytes.length > TableLimits.maxXlsxBytes) throw const TableProblem('The file is larger than 3 MB.');
  final zip = ZipDecoder().decodeBytes(bytes);
  var total = 0;
  for (final f in zip.files) {
    total += f.size;
  }
  if (total > TableLimits.maxUnzippedBytes) throw const TableProblem('The file is too large once opened.');

  // Which file holds the first sheet, and does the workbook count dates from 1904?
  var sheetPath = 'xl/worksheets/sheet1.xml';
  var date1904 = false;
  final workbook = _entry(zip, 'xl/workbook.xml');
  final rels = _entry(zip, 'xl/_rels/workbook.xml.rels');
  if (workbook != null) {
    final doc = XmlDocument.parse(workbook);
    final pr = doc.findAllElements('workbookPr').firstOrNull;
    final flag = pr?.getAttribute('date1904');
    date1904 = flag == '1' || flag == 'true';
    final sheet = doc.findAllElements('sheet').firstOrNull;
    final rid = sheet == null ? null : _attrLocal(sheet, 'id');
    if (rid != null && rels != null) {
      for (final rel in XmlDocument.parse(rels).findAllElements('Relationship')) {
        if (rel.getAttribute('Id') == rid) {
          final target = rel.getAttribute('Target') ?? '';
          if (target.isNotEmpty) {
            sheetPath = target.startsWith('/') ? target.substring(1) : 'xl/$target';
          }
        }
      }
    }
  }

  // Text that cells point to.
  final shared = <String>[];
  final sharedXml = _entry(zip, 'xl/sharedStrings.xml');
  if (sharedXml != null) {
    for (final si in XmlDocument.parse(sharedXml).findAllElements('si')) {
      final b = StringBuffer();
      for (final child in si.childElements) {
        if (child.name.local == 't') {
          b.write(child.innerText);
        } else if (child.name.local == 'r') {
          for (final t in child.childElements) {
            if (t.name.local == 't') b.write(t.innerText);
          }
        }
      }
      shared.add(b.toString());
    }
  }

  // Which cell styles show a date.
  final dateStyles = <int>{};
  final stylesXml = _entry(zip, 'xl/styles.xml');
  if (stylesXml != null) {
    final doc = XmlDocument.parse(stylesXml);
    final custom = <int, String>{};
    for (final nf in doc.findAllElements('numFmt')) {
      final id = int.tryParse(nf.getAttribute('numFmtId') ?? '');
      final code = nf.getAttribute('formatCode');
      if (id != null && code != null) custom[id] = code;
    }
    final xfs = doc.findAllElements('cellXfs').firstOrNull;
    if (xfs != null) {
      var index = 0;
      for (final xf in xfs.childElements) {
        final id = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
        if (_isDateFormat(id, custom[id])) dateStyles.add(index);
        index++;
      }
    }
  }

  final sheetXml = _entry(zip, sheetPath) ?? _entry(zip, 'xl/worksheets/sheet1.xml');
  if (sheetXml == null) throw const TableProblem('The first sheet could not be found.');

  final grid = <List<String>>[];
  for (final row in XmlDocument.parse(sheetXml).findAllElements('row')) {
    final rowNumber = int.tryParse(row.getAttribute('r') ?? '') ?? (grid.length + 1);
    if (rowNumber > 20000) throw const TableProblem('The file has more than 5,000 rows. Split it into smaller files.');

    final cells = <int, String>{};
    var maxCol = -1;
    var lastCol = -1;
    for (final c in row.findElements('c')) {
      final ref = c.getAttribute('r');
      final col = ref == null ? lastCol + 1 : _columnIndex(ref);
      lastCol = col;
      if (col < 0 || col >= TableLimits.maxColumns) continue;
      final value = _cellText(c, shared, dateStyles, date1904);
      if (value.isEmpty) continue;
      cells[col] = value;
      if (col > maxCol) maxCol = col;
    }

    while (grid.length < rowNumber - 1) {
      grid.add(const <String>[]);
    }
    grid.add([for (var i = 0; i <= maxCol; i++) cells[i] ?? '']);
  }
  return grid;
}

String _cellText(XmlElement c, List<String> shared, Set<int> dateStyles, bool date1904) {
  String value() => c.findElements('v').firstOrNull?.innerText ?? '';
  switch (c.getAttribute('t')) {
    case 's':
      final i = int.tryParse(value().trim());
      return (i != null && i >= 0 && i < shared.length) ? shared[i] : '';
    case 'inlineStr':
      final inline = c.findElements('is').firstOrNull;
      return inline == null ? '' : inline.findAllElements('t').map((e) => e.innerText).join();
    case 'b':
      return value().trim() == '1' ? 'TRUE' : 'FALSE';
    case 'e':
      return '';
    case 'str':
      return value();
    default:
      final raw = value().trim();
      if (raw.isEmpty) return '';
      final style = int.tryParse(c.getAttribute('s') ?? '');
      if (style != null && dateStyles.contains(style)) {
        final serial = double.tryParse(raw);
        if (serial != null) return _serialToIso(serial, date1904);
      }
      return raw;
  }
}

bool _isDateFormat(int id, String? code) {
  const builtIn = {14, 15, 16, 17, 22, 27, 28, 29, 30, 31, 36, 50, 51, 52, 53, 54, 55, 56, 57, 58};
  if (builtIn.contains(id)) return true;
  if (code == null) return false;
  final stripped = code
      .replaceAll(RegExp(r'"[^"]*"'), '')
      .replaceAll(RegExp(r'\[[^\]]*\]'), '')
      .replaceAll(RegExp(r'\\.'), '');
  return RegExp(r'[ydYD]').hasMatch(stripped);
}

String _serialToIso(double serial, bool date1904) {
  if (serial < 0 || serial > 2958465) return serial.toString();
  final base = date1904 ? DateTime.utc(1904, 1, 1) : DateTime.utc(1899, 12, 30);
  final d = base.add(Duration(days: serial.floor()));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// "A" is 0, "B" is 1, "AA" is 26.
int _columnIndex(String ref) {
  var n = 0;
  for (final code in ref.codeUnits) {
    if (code >= 65 && code <= 90) {
      n = n * 26 + (code - 64);
    } else if (code >= 97 && code <= 122) {
      n = n * 26 + (code - 96);
    } else {
      break;
    }
  }
  return n - 1;
}
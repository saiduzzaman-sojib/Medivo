import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/features/import/data/table_reader.dart';

Uint8List _csv(String text) => Uint8List.fromList(utf8.encode(text));

/// Builds a small .xlsx in memory: a zip of XML files.
Uint8List _xlsx(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, content) {
    final data = utf8.encode(content);
    archive.addFile(ArchiveFile(name, data.length, data));
  });
  final dynamic encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList((encoded as List).cast<int>());
}

void main() {
  group('CSV', () {
    test('reads a simple file and keeps the row numbers', () {
      final t = readTable('sales.csv', _csv('Date,Branch,Qty\n2026-11-20,Uttara,5\n'));
      expect(t.headers, ['Date', 'Branch', 'Qty']);
      expect(t.rows, [
        ['2026-11-20', 'Uttara', '5'],
      ]);
      expect(t.rowNumbers, [2]);
    });

    test('a blank line does not shift the row numbers', () {
      final t = readTable('a.csv', _csv('a,b\n1,2\n\n3,4\n'));
      expect(t.rows.length, 2);
      expect(t.rowNumbers, [2, 4]);
    });

    test('a byte order mark and a semicolon separator are handled', () {
      final t = readTable('a.csv', _csv('\uFEFFDate;Qty\n1;2\n'));
      expect(t.headers, ['Date', 'Qty']);
      expect(t.rows.first, ['1', '2']);
    });

    test('quoted commas and doubled quotes are kept', () {
      final t = readTable('a.csv', _csv('a,b\n"x, y","say ""hi"""\n'));
      expect(t.rows.first, ['x, y', 'say "hi"']);
    });

    test('short rows are padded and blank headers get a name', () {
      final t = readTable('a.csv', _csv('a,,c\n1\n'));
      expect(t.headers, ['a', 'Column 2', 'c']);
      expect(t.rows.first, ['1', '', '']);
    });

    test('problems are explained', () {
      expect(() => readTable('a.csv', _csv('')), throwsA(isA<TableProblem>()));
      expect(() => readTable('a.csv', _csv('a,b\n')), throwsA(isA<TableProblem>()));
      expect(() => readTable('a.csv', _csv('a,b\n"open,1\n')), throwsA(isA<TableProblem>()));
      expect(() => readTable('a.xls', _csv('x')), throwsA(isA<TableProblem>()));
      expect(() => readTable('a.pdf', _csv('x')), throwsA(isA<TableProblem>()));
      expect(() => readTable('a.csv', Uint8List(TableLimits.maxCsvBytes + 1)), throwsA(isA<TableProblem>()));
    });

    test('more than 5,000 data rows is refused', () {
      final text = StringBuffer('a,b\n');
      for (var i = 0; i < 5001; i++) {
        text.write('$i,x\n');
      }
      expect(() => readTable('a.csv', _csv(text.toString())), throwsA(isA<TableProblem>()));
    });
  });

  group('XLSX', () {
    const workbook = '<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>';
    const rels = '<Relationships><Relationship Id="rId1" Target="worksheets/sheet2.xml"/></Relationships>';
    const shared = '<sst><si><t>Date</t></si><si><t>Branch</t></si><si><t>Qty</t></si>'
        '<si><r><t>Utt</t></r><r><t>ara</t></r></si></sst>';
    const styles = '<styleSheet><numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
        '<cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="164"/></cellXfs></styleSheet>';
    const sheet = '<worksheet><sheetData>'
        '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>'
        '<row r="2"><c r="A2" s="1"><v>46346</v></c><c r="B2" t="s"><v>3</v></c><c r="C2"><v>12</v></c></row>'
        '<row r="4"><c r="A4" s="1"><v>46347</v></c><c r="C4" t="inlineStr"><is><t>7</t></is></c></row>'
        '</sheetData></worksheet>';

    test('reads shared text, numbers, dates and the right sheet file', () {
      final bytes = _xlsx({
        'xl/workbook.xml': workbook,
        'xl/_rels/workbook.xml.rels': rels,
        'xl/sharedStrings.xml': shared,
        'xl/styles.xml': styles,
        'xl/worksheets/sheet2.xml': sheet,
      });
      final t = readTable('stock.xlsx', bytes);
      expect(t.headers, ['Date', 'Branch', 'Qty']);
      expect(t.rows, [
        ['2026-11-20', 'Uttara', '12'],
        ['2026-11-21', '', '7'],
      ]);
      expect(t.rowNumbers, [2, 4]);
    });

    test('a file that is not an Excel file is refused with a message', () {
      expect(() => readTable('x.xlsx', _csv('this is not a zip')), throwsA(isA<TableProblem>()));
    });
  });
}
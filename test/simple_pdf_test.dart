import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/features/savings/data/simple_pdf.dart';

void main() {
  test('widths follow the standard Helvetica tables', () {
    expect(pdfTextWidth('A', 1000), 667);
    expect(pdfTextWidth('A', 10), closeTo(6.67, 0.001));
    expect(pdfTextWidth('Tk 1,234,567', 11, bold: true), closeTo(64.8, 0.1));
    expect(pdfTextWidth('', 11), 0);
  });

  test('the file is laid out so a reader can find every object', () {
    final pdf = SimplePdf(documentTitle: 'Test (report)');
    pdf.bigTitle('MEDIVO savings report');
    pdf.heading('Section (one)');
    pdf.line('Saved', 'Tk 1,200', strong: true);
    pdf.paragraph('A note that is short.');
    final bytes = pdf.build();

    expect(String.fromCharCodes(bytes.take(8)), '%PDF-1.4');
    expect(bytes.every((b) => b < 128), isTrue);

    final text = latin1.decode(bytes);
    expect(text, contains('%%EOF'));
    expect(text, contains('/Count 1'));

    // startxref points at the table, and every table entry points at "N 0 obj"
    final at = int.parse(RegExp(r'startxref\n(\d+)\n').firstMatch(text)!.group(1)!);
    expect(text.substring(at).startsWith('xref'), isTrue);
    final entries = RegExp(r'(\d{10}) 00000 n \n').allMatches(text).map((m) => int.parse(m.group(1)!)).toList();
    expect(entries.length, 7); // catalog, pages, two fonts, info, page, content
    for (var i = 0; i < entries.length; i++) {
      expect(text.substring(entries[i]).startsWith('${i + 1} 0 obj'), isTrue, reason: 'object ${i + 1}');
    }
  });

  test('brackets and backslashes in the text are escaped', () {
    final pdf = SimplePdf();
    pdf.line(r'a (b) c\d', 'Tk 1');
    final text = latin1.decode(pdf.build());
    expect(text, contains(r'(a \(b\) c\\d)'));
  });

  test('anything outside plain letters becomes a question mark', () {
    final pdf = SimplePdf(documentTitle: 'T');
    pdf.paragraph('Taka ৳ 12 · ok');
    final bytes = pdf.build();
    expect(bytes.every((b) => b < 128), isTrue);
    expect(latin1.decode(bytes), contains('(Taka ? 12 ? ok)'));
  });

  test('a long page list starts new pages', () {
    final pdf = SimplePdf();
    for (var i = 0; i < 120; i++) {
      pdf.line('Row $i', 'Tk $i');
    }
    expect(pdf.pageCount, greaterThanOrEqualTo(3));
    final text = latin1.decode(pdf.build());
    expect(text, contains('/Count ${pdf.pageCount}'));
  });

  test('a label that is too long is cut and the value stays', () {
    final pdf = SimplePdf();
    pdf.line('X' * 300, 'Tk 1,234,567', strong: true);
    final text = latin1.decode(pdf.build());
    expect(text, contains('...)'));
    expect(text, contains('(Tk 1,234,567)'));
  });

  test('a long note wraps instead of running off the page', () {
    final pdf = SimplePdf();
    pdf.paragraph('word ' * 200);
    final text = latin1.decode(pdf.build());
    expect(RegExp(r'\) Tj ET').allMatches(text).length, greaterThan(3));
  });
}
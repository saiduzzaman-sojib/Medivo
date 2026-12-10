import 'dart:convert';
import 'dart:typed_data';

// Widths of the standard Helvetica fonts for the characters 32 to 126, per 1000 units of size.
// They let a value be pushed to the right edge, and a long text be wrapped or cut.
const List<int> _regular = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
  333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
];

const List<int> _bold = [
  278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611,
  975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556,
  333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
  611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584,
];

/// The width in points of [text] at [size], in Helvetica or Helvetica Bold.
double pdfTextWidth(String text, double size, {bool bold = false}) {
  final table = bold ? _bold : _regular;
  var total = 0;
  for (final unit in text.codeUnits) {
    final i = unit - 32;
    total += (i >= 0 && i < table.length) ? table[i] : 556;
  }
  return total * size / 1000;
}

/// Only plain letters, digits and signs: anything else becomes a question mark.
String _clean(String s) {
  final b = StringBuffer();
  for (final unit in s.codeUnits) {
    b.writeCharCode((unit >= 32 && unit <= 126) ? unit : 63);
  }
  return b.toString();
}

String _esc(String s) =>
    _clean(s).replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

String _n(double v) => v.toStringAsFixed(2);

/// A small writer for plain text reports: A4 pages, one font family, no pictures.
/// It needs no package, so it works on every platform.
class SimplePdf {
  SimplePdf({this.documentTitle = ''});

  static const double pageWidth = 595;
  static const double pageHeight = 842;
  static const double margin = 44;
  static const double _top = 48;
  static const double _bottom = 52;

  final String documentTitle;

  final List<String> _done = <String>[];
  StringBuffer _page = StringBuffer();
  double _y = pageHeight - _top;

  double get contentWidth => pageWidth - 2 * margin;

  /// Pages written so far, including the one being filled.
  int get pageCount => _done.length + 1;

  void _newPage() {
    _done.add(_page.toString());
    _page = StringBuffer();
    _y = pageHeight - _top;
  }

  void _ensure(double height) {
    if (_y - height < _bottom) _newPage();
  }

  void _draw(String s, double x, double y, double size, {bool bold = false, double gray = 0}) {
    _page.write('${_n(gray)} g BT /${bold ? 'F2' : 'F1'} ${_n(size)} Tf ${_n(x)} ${_n(y)} Td (${_esc(s)}) Tj ET\n');
  }

  void _rule() {
    _page.write('0.75 G 0.6 w ${_n(margin)} ${_n(_y)} m ${_n(pageWidth - margin)} ${_n(_y)} l S\n');
  }

  void bigTitle(String text) {
    _ensure(40);
    _y -= 24;
    _draw(text, margin, _y, 20, bold: true);
    _y -= 4;
  }

  void gap([double height = 8]) => _y -= height;

  /// A section heading with a line under it.
  void heading(String text) {
    _ensure(60);
    _y -= 16;
    _y -= 13;
    _draw(text, margin, _y, 13, bold: true);
    _y -= 6;
    _rule();
    _y -= 6;
  }

  /// A label on the left and a value on the right edge.
  void line(String label, String value, {bool strong = false}) {
    const size = 11.0;
    _ensure(20);
    _y -= 14;
    final v = _clean(value);
    final valueWidth = pdfTextWidth(v, size, bold: strong);
    var text = _clean(label);
    final room = contentWidth - valueWidth - 12;
    if (pdfTextWidth(text, size, bold: strong) > room) {
      while (text.length > 1 && pdfTextWidth('$text...', size, bold: strong) > room) {
        text = text.substring(0, text.length - 1);
      }
      text = '$text...';
    }
    _draw(text, margin, _y, size, bold: strong);
    _draw(v, pageWidth - margin - valueWidth, _y, size, bold: strong);
    _y -= 3;
  }

  /// Text that wraps at the page width.
  void paragraph(String text, {double size = 9, double gray = 0.35}) {
    var current = '';
    void flush() {
      if (current.isEmpty) return;
      _ensure(size + 6);
      _y -= size + 3;
      _draw(current, margin, _y, size, gray: gray);
      current = '';
    }

    for (final word in _clean(text).split(' ')) {
      if (word.isEmpty) continue;
      final next = current.isEmpty ? word : '$current $word';
      if (current.isNotEmpty && pdfTextWidth(next, size) > contentWidth) {
        flush();
        current = word;
      } else {
        current = next;
      }
    }
    flush();
  }

  /// The finished file.
  Uint8List build() {
    final pages = <String>[..._done, _page.toString()];
    final out = StringBuffer();
    final offsets = <int>[];
    var length = 0; // every character is plain ASCII, so characters equal bytes

    void write(String s) {
      out.write(s);
      length += s.length;
    }

    void object(int id, String body) {
      offsets.add(length);
      write('$id 0 obj\n$body\nendobj\n');
    }

    write('%PDF-1.4\n');
    final kids = [for (var i = 0; i < pages.length; i++) '${6 + 2 * i} 0 R'].join(' ');
    object(1, '<< /Type /Catalog /Pages 2 0 R >>');
    object(2, '<< /Type /Pages /Count ${pages.length} /Kids [$kids] >>');
    object(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    object(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
    object(5, '<< /Title (${_esc(documentTitle)}) /Producer (MEDIVO) >>');
    for (var i = 0; i < pages.length; i++) {
      final id = 6 + 2 * i;
      final content = pages[i];
      object(
        id,
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageWidth.toInt()} ${pageHeight.toInt()}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${id + 1} 0 R >>',
      );
      object(id + 1, '<< /Length ${content.length} >>\nstream\n$content\nendstream');
    }

    final xrefAt = length;
    write('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
    for (final o in offsets) {
      write('${o.toString().padLeft(10, '0')} 00000 n \n');
    }
    write('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R /Info 5 0 R >>\nstartxref\n$xrefAt\n%%EOF\n');
    return Uint8List.fromList(latin1.encode(out.toString()));
  }
}
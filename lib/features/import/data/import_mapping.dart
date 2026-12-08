import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'table_reader.dart';

/// What can be imported.
enum DataKind {
  sales('Sales history', 'Units sold each day, per branch and medicine. Forecasts are built from this.'),
  stock('Stock on hand', 'Your batches with expiry dates. Use this to load your opening stock.'),
  medicines('Medicine list', 'Codes, names, pack sizes and prices of your medicines.');

  const DataKind(this.title, this.summary);

  final String title;
  final String summary;

  bool get hasDates => this != DataKind.medicines;

  List<FieldSpec> get fields => switch (this) {
        DataKind.sales => const [
            FieldSpec(ImportField.date, 'Date', 'the day of the sale', _date, example: '20/11/2026'),
            FieldSpec(ImportField.branch, 'Branch', 'the branch name', _branch, example: 'Uttara'),
            FieldSpec(ImportField.product, 'Medicine', 'the product code or the name', _product,
                example: 'NAPA500'),
            FieldSpec(ImportField.quantity, 'Quantity sold', 'units sold that day', _quantity, example: '12'),
            FieldSpec(ImportField.flag, 'Flag', 'marks a promotion, stockout or return day', _flag,
                required: false),
          ],
        DataKind.stock => const [
            FieldSpec(ImportField.product, 'Medicine', 'the product code or the name', _product,
                example: 'NAPA500'),
            FieldSpec(ImportField.branch, 'Branch', 'the branch that holds the stock', _branch,
                example: 'Uttara'),
            FieldSpec(ImportField.batchCode, 'Batch number', 'the batch number on the pack', _batch,
                example: 'B-1001'),
            FieldSpec(ImportField.quantity, 'Quantity', 'units in stock', _quantity, example: '240'),
            FieldSpec(ImportField.expiry, 'Expiry', 'for example 03/2027 or 31/03/2027', _expiry,
                example: '03/2027'),
          ],
        DataKind.medicines => const [
            FieldSpec(ImportField.code, 'Product code', 'a short unique code', _code, example: 'NAPA500'),
            FieldSpec(ImportField.name, 'Name', 'the medicine name', _name, example: 'Napa 500mg'),
            FieldSpec(ImportField.pack, 'Pack size', 'units in one pack', _pack, example: '100'),
            FieldSpec(ImportField.price, 'Price per unit', 'in taka', _price, example: '1.20'),
            FieldSpec(ImportField.lead, 'Lead time (days)', 'days to get a new order. Empty means 3',
                _lead, required: false, example: '3'),
          ],
      };

  /// A small example the person can copy into a spreadsheet.
  String get example => switch (this) {
        DataKind.sales =>
          'date,branch,product_code,quantity\n2026-11-20,Uttara,NAPA500,12\n2026-11-21,Uttara,NAPA500,9\n',
        DataKind.stock =>
          'product_code,branch,batch_code,quantity,expiry\nNAPA500,Uttara,B-1001,240,03/2027\nNAPA500,Mirpur,B-1002,120,2027-05-31\n',
        DataKind.medicines =>
          'code,name,pack_size,price,lead_time_days\nNAPA500,Napa 500mg,100,1.20,3\nSECLO20,Seclo 20mg,30,3.00,5\n',
      };
}

enum ImportField { date, branch, product, quantity, flag, batchCode, expiry, code, name, pack, price, lead }

class FieldSpec {
  const FieldSpec(this.field, this.label, this.hint, this.synonyms, {this.required = true, this.example = ''});

  final ImportField field;
  final String label;
  final String hint;

  /// Column names that mean this field, written in lower case without spaces or signs.
  final Set<String> synonyms;
  final bool required;
  final String example;
}

const _date = {'date', 'day', 'saledate', 'solddate', 'soldon', 'transactiondate', 'invoicedate', 'billdate'};
const _branch = {'branch', 'branchname', 'store', 'shop', 'outlet', 'location', 'pharmacy', 'site'};
const _product = {
  'productcode', 'product', 'medicine', 'medicinename', 'medicinecode', 'item', 'itemcode', 'itemname',
  'drug', 'drugname', 'sku', 'productname',
};
const _quantity = {
  'quantity', 'qty', 'units', 'unitssold', 'qtysold', 'soldqty', 'quantitysold', 'pcs', 'count',
  'stock', 'onhand', 'balance', 'closingstock', 'qtyonhand', 'sales',
};
const _flag = {'flag', 'type', 'note', 'promotion', 'status'};
const _batch = {'batch', 'batchno', 'batchnumber', 'batchcode', 'lot', 'lotno', 'lotnumber'};
const _expiry = {'expiry', 'expirydate', 'expiredate', 'expdate', 'exp', 'expires', 'expiration', 'expirationdate'};
const _code = {'code', 'productcode', 'itemcode', 'sku', 'medicinecode'};
const _name = {'name', 'medicinename', 'medicine', 'productname', 'itemname', 'description', 'drug', 'drugname'};
const _pack = {'packsize', 'pack', 'packqty', 'unitsperpack', 'pcsperpack', 'boxsize'};
const _price = {'price', 'unitprice', 'rate', 'mrp', 'cost', 'tradeprice', 'tp', 'sellingprice', 'priceperunit'};
const _lead = {'leadtime', 'leaddays', 'leadtimedays', 'deliverydays'};

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Matches the column names of the file to the fields. A column is used once.
Map<ImportField, int?> autoMap(DataKind kind, List<String> headers) {
  final mapping = <ImportField, int?>{};
  final used = <int>{};
  final names = [for (final h in headers) _norm(h)];
  for (final spec in kind.fields) {
    int? found;
    for (var i = 0; i < names.length; i++) {
      if (!used.contains(i) && spec.synonyms.contains(names[i])) {
        found = i;
        break;
      }
    }
    if (found == null) {
      for (var i = 0; i < names.length; i++) {
        if (!used.contains(i) && spec.synonyms.any((s) => s.length >= 3 && names[i].contains(s))) {
          found = i;
          break;
        }
      }
    }
    if (found != null) used.add(found);
    mapping[spec.field] = found;
  }
  return mapping;
}

// -------------------------------------------------------------------- values

enum DateOrder { dayFirst, monthFirst }

/// Looks at the dates written as 20/11/2026 and decides which number is the day.
DateOrder detectDateOrder(Iterable<String> values) {
  var firstOver12 = false;
  var secondOver12 = false;
  final pattern = RegExp(r'^\s*(\d{1,2})[-/.](\d{1,2})[-/.]\d{2,4}');
  for (final v in values.take(500)) {
    final m = pattern.firstMatch(v);
    if (m == null) continue;
    if (int.parse(m[1]!) > 12) firstOver12 = true;
    if (int.parse(m[2]!) > 12) secondOver12 = true;
  }
  return (secondOver12 && !firstOver12) ? DateOrder.monthFirst : DateOrder.dayFirst;
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

String? _iso(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || y < 1900 || y > 2200) return null;
  final dt = DateTime.utc(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

int _year(String s) {
  final n = int.parse(s);
  if (s.length <= 2) return n < 70 ? 2000 + n : 1900 + n;
  return n;
}

/// Returns a date as yyyy-mm-dd, or null when it is not understood.
String? parseDate(String raw, DateOrder order) {
  final s = raw.trim();
  if (s.isEmpty) return null;

  final named = RegExp(r'^(\d{1,2})[\s\-/.,]+([A-Za-z]{3,9})[\s\-/.,]+(\d{2,4})(?!\d)').firstMatch(s);
  if (named != null) {
    final month = _months[named[2]!.toLowerCase().substring(0, 3)];
    return month == null ? null : _iso(_year(named[3]!), month, int.parse(named[1]!));
  }
  final named2 = RegExp(r'^([A-Za-z]{3,9})[\s\-/.,]+(\d{1,2})[\s\-/.,]+(\d{2,4})(?!\d)').firstMatch(s);
  if (named2 != null) {
    final month = _months[named2[1]!.toLowerCase().substring(0, 3)];
    return month == null ? null : _iso(_year(named2[3]!), month, int.parse(named2[2]!));
  }

  final numeric = RegExp(r'^(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})(?!\d)').firstMatch(s);
  if (numeric == null) return null;
  final a = numeric[1]!;
  final b = int.parse(numeric[2]!);
  final c = numeric[3]!;
  if (a.length == 4) return _iso(int.parse(a), b, int.parse(c));
  if (c.length == 3) return null;
  final year = _year(c);
  final first = int.parse(a);
  var day = order == DateOrder.dayFirst ? first : b;
  var month = order == DateOrder.dayFirst ? b : first;
  if (month > 12 && day <= 12) {
    final t = day;
    day = month;
    month = t;
  }
  return _iso(year, month, day);
}

String? _lastDay(int y, int m) {
  if (m < 1 || m > 12) return null;
  return _iso(y, m, DateTime.utc(y, m + 1, 0).day);
}

/// An expiry is often only a month and a year (03/2027). That means the last day of that month.
String? parseExpiry(String raw, DateOrder order) {
  final s = raw.trim();
  final full = parseDate(s, order);
  if (full != null) return full;

  var m = RegExp(r'^(\d{1,2})[-/.](\d{4})$').firstMatch(s);
  if (m != null) return _lastDay(int.parse(m[2]!), int.parse(m[1]!));
  m = RegExp(r'^(\d{4})[-/.](\d{1,2})$').firstMatch(s);
  if (m != null) return _lastDay(int.parse(m[1]!), int.parse(m[2]!));
  m = RegExp(r'^(\d{1,2})[-/.](\d{2})$').firstMatch(s);
  if (m != null) return _lastDay(_year(m[2]!), int.parse(m[1]!));
  m = RegExp(r'^([A-Za-z]{3,9})[\s\-/.,]*(\d{2,4})$').firstMatch(s);
  if (m != null) {
    final month = _months[m[1]!.toLowerCase().substring(0, 3)];
    return month == null ? null : _lastDay(_year(m[2]!), month);
  }
  return null;
}

/// A whole number such as 12, 1,200 or 1,00,000. Returns null for anything else.
int? parseWhole(String raw) {
  var s = raw.trim().replaceAll(' ', '');
  if (s.isEmpty) return null;
  if (RegExp(r'^\d{1,3}(,\d{2,3})+$').hasMatch(s)) s = s.replaceAll(',', '');
  final m = RegExp(r'^(\d+)(\.0+)?$').firstMatch(s);
  if (m == null) return null;
  final n = int.tryParse(m[1]!);
  if (n == null || n > 100000000) return null;
  return n;
}

/// A price such as 7.5, 1,200.50 or ৳12. Returns the number as text, or null.
String? parsePrice(String raw) {
  var s = raw
      .trim()
      .replaceAll(RegExp(r'(৳|\$|bdt|tk\.?|taka)', caseSensitive: false), '')
      .replaceAll(' ', '');
  if (RegExp(r'^\d{1,3}(,\d{2,3})+(\.\d+)?$').hasMatch(s)) s = s.replaceAll(',', '');
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) return null;
  if (double.parse(s) > 1000000) return null;
  return s;
}

// --------------------------------------------------------------------- build

typedef MedicineRef = ({String code, String name});

class RowProblem {
  const RowProblem(this.row, this.message);

  final int row;
  final String message;

  String get text => 'Row $row: $message';
}

class BuiltImport {
  const BuiltImport({
    required this.rows,
    required this.sourceRows,
    required this.problems,
    required this.totalRows,
    required this.fingerprint,
  });

  /// The rows that are ready to send, in the shape the database expects.
  final List<Map<String, String>> rows;

  /// For every ready row, its row number in the person's file.
  final List<int> sourceRows;

  final List<RowProblem> problems;
  final int totalRows;

  /// Same data gives the same fingerprint, whatever the file format.
  final String fingerprint;
}

/// Turns the file into rows for the database. Rows that cannot be used are listed
/// with the reason and are left out.
BuiltImport buildImport({
  required DataKind kind,
  required RawTable table,
  required Map<ImportField, int?> mapping,
  required DateOrder dateOrder,
  required List<MedicineRef> medicines,
  required List<String> branches,
  required DateTime today,
}) {
  final todayIso = _iso(today.year, today.month, today.day)!;
  final byCode = {for (final m in medicines) m.code.toUpperCase(): m.code};
  final byName = {for (final m in medicines) m.name.toLowerCase(): m.code};
  final branchByName = {for (final b in branches) b.toLowerCase(): b};

  String cell(List<String> row, ImportField f) {
    final i = mapping[f];
    if (i == null || i >= row.length) return '';
    return row[i].trim();
  }

  String? product(String raw) => byCode[raw.toUpperCase()] ?? byName[raw.toLowerCase()];

  final seen = <String>{};

  (Map<String, String>?, String?) salesRow(List<String> row) {
    final rawDate = cell(row, ImportField.date);
    final date = parseDate(rawDate, dateOrder);
    if (date == null) return (null, 'the date "$rawDate" is not understood');
    if (date.compareTo(todayIso) > 0) return (null, 'the date $date is in the future');
    final rawBranch = cell(row, ImportField.branch);
    final branch = branchByName[rawBranch.toLowerCase()];
    if (branch == null) return (null, 'unknown branch "$rawBranch"');
    final rawProduct = cell(row, ImportField.product);
    final code = product(rawProduct);
    if (code == null) return (null, 'unknown medicine "$rawProduct"');
    final rawQty = cell(row, ImportField.quantity);
    final qty = parseWhole(rawQty);
    if (qty == null) return (null, 'the quantity "$rawQty" is not a whole number');
    final out = {'date': date, 'branch': branch, 'product_code': code, 'quantity': '$qty'};
    final flag = cell(row, ImportField.flag).toLowerCase();
    if (flag.isNotEmpty) out['flag'] = flag;
    return (out, null);
  }

  (Map<String, String>?, String?) stockRow(List<String> row) {
    final rawProduct = cell(row, ImportField.product);
    final code = product(rawProduct);
    if (code == null) return (null, 'unknown medicine "$rawProduct"');
    final rawBranch = cell(row, ImportField.branch);
    final branch = branchByName[rawBranch.toLowerCase()];
    if (branch == null) return (null, 'unknown branch "$rawBranch"');
    final batch = cell(row, ImportField.batchCode);
    if (batch.isEmpty) return (null, 'the batch number is missing');
    if (batch.length > 40) return (null, 'the batch number is longer than 40 characters');
    final rawQty = cell(row, ImportField.quantity);
    final qty = parseWhole(rawQty);
    if (qty == null || qty < 1) return (null, 'the quantity "$rawQty" must be a whole number above zero');
    final rawExpiry = cell(row, ImportField.expiry);
    final expiry = parseExpiry(rawExpiry, dateOrder);
    if (expiry == null) return (null, 'the expiry "$rawExpiry" is not understood');
    if (expiry.compareTo(todayIso) <= 0) return (null, 'this batch has already expired ($expiry)');
    if (!seen.add('$code|$branch|${batch.toLowerCase()}')) {
      return (null, 'this batch appears twice in the file');
    }
    return ({'product_code': code, 'branch': branch, 'batch_code': batch, 'quantity': '$qty', 'expires': expiry}, null);
  }

  (Map<String, String>?, String?) medicineRow(List<String> row) {
    final code = cell(row, ImportField.code).toUpperCase();
    if (!RegExp(r'^[A-Z0-9_-]{2,30}$').hasMatch(code)) {
      return (null, 'the product code "$code" needs 2 to 30 letters, digits, dashes or underscores');
    }
    final name = cell(row, ImportField.name);
    if (name.isEmpty || name.length > 80) return (null, 'the name must be 1 to 80 characters');
    final pack = parseWhole(cell(row, ImportField.pack));
    if (pack == null || pack < 1 || pack > 100000) return (null, 'the pack size must be a whole number from 1 to 100000');
    final price = parsePrice(cell(row, ImportField.price));
    if (price == null) return (null, 'the price is missing or not a number');
    final rawLead = cell(row, ImportField.lead);
    final lead = rawLead.isEmpty ? 3 : parseWhole(rawLead);
    if (lead == null || lead > 365) return (null, 'the lead time must be a whole number of days from 0 to 365');
    if (!seen.add(code)) return (null, 'this product code appears twice in the file');
    return ({'code': code, 'name': name, 'pack': '$pack', 'price': price, 'lead': '$lead'}, null);
  }

  final rows = <Map<String, String>>[];
  final sourceRows = <int>[];
  final problems = <RowProblem>[];
  for (var i = 0; i < table.rows.length; i++) {
    final line = table.rows[i];
    final (out, problem) = switch (kind) {
      DataKind.sales => salesRow(line),
      DataKind.stock => stockRow(line),
      DataKind.medicines => medicineRow(line),
    };
    if (out != null) {
      rows.add(out);
      sourceRows.add(table.rowNumbers[i]);
    } else {
      problems.add(RowProblem(table.rowNumbers[i], problem ?? 'the row cannot be used'));
    }
  }

  final fingerprint = sha256.convert(utf8.encode('${kind.name}|${jsonEncode(rows)}')).toString();
  return BuiltImport(
    rows: rows,
    sourceRows: sourceRows,
    problems: problems,
    totalRows: table.rows.length,
    fingerprint: fingerprint,
  );
}

/// One line that shows a ready row in plain words.
String describeRow(DataKind kind, Map<String, String> r) => switch (kind) {
      DataKind.sales => '${r['date']} · ${r['branch']} · ${r['product_code']} · ${r['quantity']} units',
      DataKind.stock =>
        '${r['product_code']} · ${r['branch']} · batch ${r['batch_code']} · ${r['quantity']} units · expires ${r['expires']}',
      DataKind.medicines =>
        '${r['code']} · ${r['name']} · pack of ${r['pack']} · ৳${r['price']} each · lead ${r['lead']} days',
    };
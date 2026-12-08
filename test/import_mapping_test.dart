import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/features/import/data/import_mapping.dart';
import 'package:medivo/features/import/data/table_reader.dart';

RawTable _table(List<String> headers, List<List<String>> rows) => RawTable(
      headers: headers,
      rows: rows,
      rowNumbers: [for (var i = 0; i < rows.length; i++) i + 2],
    );

final _today = DateTime.utc(2026, 12, 8);
const _meds = <MedicineRef>[(code: 'NAPA500', name: 'Napa 500mg')];
const _branches = ['Uttara', 'Mirpur'];

BuiltImport _build(DataKind kind, RawTable t, {DateOrder order = DateOrder.dayFirst}) => buildImport(
      kind: kind,
      table: t,
      mapping: autoMap(kind, t.headers),
      dateOrder: order,
      medicines: _meds,
      branches: _branches,
      today: _today,
    );

void main() {
  group('values', () {
    test('dates', () {
      expect(parseDate('2026-11-20', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('20/11/2026', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('11/20/2026', DateOrder.monthFirst), '2026-11-20');
      expect(parseDate('03/04/2026', DateOrder.dayFirst), '2026-04-03');
      expect(parseDate('03/04/2026', DateOrder.monthFirst), '2026-03-04');
      expect(parseDate('11/20/2026', DateOrder.dayFirst), '2026-11-20'); // 20 cannot be a month
      expect(parseDate('20-Nov-2026', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('Nov 20, 2026', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('20/11/26', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('2026-11-20T10:30:00', DateOrder.dayFirst), '2026-11-20');
      expect(parseDate('31/02/2026', DateOrder.dayFirst), isNull);
      expect(parseDate('hello', DateOrder.dayFirst), isNull);
      expect(parseDate('', DateOrder.dayFirst), isNull);
    });

    test('the date order is found from the data', () {
      expect(detectDateOrder(['20/11/2026', '05/12/2026']), DateOrder.dayFirst);
      expect(detectDateOrder(['11/20/2026', '12/05/2026']), DateOrder.monthFirst);
      expect(detectDateOrder(['03/04/2026']), DateOrder.dayFirst);
    });

    test('an expiry with only a month means the last day of that month', () {
      expect(parseExpiry('03/2027', DateOrder.dayFirst), '2027-03-31');
      expect(parseExpiry('2027-02', DateOrder.dayFirst), '2027-02-28');
      expect(parseExpiry('Feb 2028', DateOrder.dayFirst), '2028-02-29');
      expect(parseExpiry('12/27', DateOrder.dayFirst), '2027-12-31');
      expect(parseExpiry('12-2027', DateOrder.dayFirst), '2027-12-31');
      expect(parseExpiry('Mar-27', DateOrder.dayFirst), '2027-03-31');
      expect(parseExpiry('2027-03-15', DateOrder.dayFirst), '2027-03-15');
      expect(parseExpiry('13/2027', DateOrder.dayFirst), isNull);
    });

    test('whole numbers', () {
      expect(parseWhole('1,200'), 1200);
      expect(parseWhole('1,00,000'), 100000);
      expect(parseWhole('5.0'), 5);
      expect(parseWhole(' 12 '), 12);
      expect(parseWhole('5.5'), isNull);
      expect(parseWhole('-3'), isNull);
      expect(parseWhole('abc'), isNull);
      expect(parseWhole(''), isNull);
    });

    test('prices', () {
      expect(parsePrice('৳1,200.50'), '1200.50');
      expect(parsePrice('Tk 7.5'), '7.5');
      expect(parsePrice('BDT 12'), '12');
      expect(parsePrice('1.20'), '1.20');
      expect(parsePrice('-2'), isNull);
      expect(parsePrice('abc'), isNull);
    });
  });

  group('matching columns', () {
    test('common names are matched, each column once', () {
      final sales = autoMap(DataKind.sales, ['Date', 'Shop', 'Item', 'Qty Sold']);
      expect(sales[ImportField.date], 0);
      expect(sales[ImportField.branch], 1);
      expect(sales[ImportField.product], 2);
      expect(sales[ImportField.quantity], 3);
      expect(sales[ImportField.flag], isNull);

      final stock = autoMap(DataKind.stock, ['Item', 'Branch', 'Batch No', 'Qty', 'Expiry Date']);
      expect(stock[ImportField.product], 0);
      expect(stock[ImportField.batchCode], 2);
      expect(stock[ImportField.quantity], 3);
      expect(stock[ImportField.expiry], 4);

      final meds = autoMap(DataKind.medicines, ['Code', 'Name', 'Pack Size', 'Price', 'Lead Time']);
      expect(meds[ImportField.code], 0);
      expect(meds[ImportField.name], 1);
      expect(meds[ImportField.pack], 2);
      expect(meds[ImportField.price], 3);
      expect(meds[ImportField.lead], 4);
    });
  });

  group('sales rows', () {
    final table = _table(['Date', 'Shop', 'Item', 'Qty'], [
      ['20/11/2026', 'uttara', 'napa 500mg', '12'],
      ['21/11/2026', 'Uttara', 'NAPA500', '5.5'],
      ['22/11/2026', 'Banani', 'NAPA500', '1'],
      ['09/12/2026', 'Uttara', 'NAPA500', '1'],
    ]);

    test('good rows are cleaned, bad rows are left out with a reason', () {
      final b = _build(DataKind.sales, table);
      expect(b.rows, [
        {'date': '2026-11-20', 'branch': 'Uttara', 'product_code': 'NAPA500', 'quantity': '12'},
      ]);
      expect(b.sourceRows, [2]);
      expect(b.problems.map((p) => p.row), [3, 4, 5]);
      expect(b.problems[0].message, contains('quantity'));
      expect(b.problems[1].message, contains('branch'));
      expect(b.problems[2].message, contains('future'));
      expect(b.totalRows, 4);
    });

    test('the fingerprint follows the data, not the file', () {
      final a = _build(DataKind.sales, table);
      final b = _build(DataKind.sales, table);
      final other = _build(
        DataKind.sales,
        _table(['Date', 'Shop', 'Item', 'Qty'], [
          ['20/11/2026', 'Uttara', 'NAPA500', '13'],
        ]),
      );
      expect(a.fingerprint, b.fingerprint);
      expect(a.fingerprint, isNot(other.fingerprint));
    });

    test('an optional flag is passed on in lower case', () {
      final t = _table(['Date', 'Branch', 'Product', 'Qty', 'Flag'], [
        ['2026-11-20', 'Uttara', 'NAPA500', '3', 'Promotion'],
      ]);
      expect(_build(DataKind.sales, t).rows.first['flag'], 'promotion');
    });
  });

  group('stock rows', () {
    final table = _table(['Item', 'Branch', 'Batch', 'Qty', 'Expiry'], [
      ['NAPA500', 'Uttara', 'B-1', '100', '03/2027'],
      ['NAPA500', 'Uttara', 'B-2', '10', '01/2020'],
      ['NAPA500', 'Uttara', 'B-1', '5', '05/2027'],
      ['NAPA500', 'Uttara', '', '5', '05/2027'],
      ['NAPA500', 'Uttara', 'B-9', '0', '05/2027'],
    ]);

    test('opening stock rows are checked', () {
      final b = _build(DataKind.stock, table);
      expect(b.rows, [
        {
          'product_code': 'NAPA500',
          'branch': 'Uttara',
          'batch_code': 'B-1',
          'quantity': '100',
          'expires': '2027-03-31',
        },
      ]);
      expect(b.problems.length, 4);
      expect(b.problems[0].message, contains('expired'));
      expect(b.problems[1].message, contains('twice'));
      expect(b.problems[2].message, contains('batch number'));
      expect(b.problems[3].message, contains('above zero'));
    });
  });

  group('medicine rows', () {
    final table = _table(['Code', 'Name', 'Pack Size', 'Price', 'Lead Time'], [
      ['pan20', 'Pantonix 20mg', '30', '7.5', '4'],
      ['PAN20', 'Duplicate', '1', '1', '1'],
      ['X', 'Bad code', '1', '1', '1'],
      ['PAN30', 'No price', '10', '', '2'],
      ['PAN40', 'Default lead', '10', '2', ''],
    ]);

    test('codes are put in capitals, an empty lead time becomes 3', () {
      final b = _build(DataKind.medicines, table);
      expect(b.rows.length, 2);
      expect(b.rows[0], {'code': 'PAN20', 'name': 'Pantonix 20mg', 'pack': '30', 'price': '7.5', 'lead': '4'});
      expect(b.rows[1]['code'], 'PAN40');
      expect(b.rows[1]['lead'], '3');
      expect(b.problems.length, 3);
      expect(b.problems[0].message, contains('twice'));
      expect(b.problems[1].message, contains('code'));
      expect(b.problems[2].message, contains('price'));
    });
  });

  test('a ready row is shown in plain words', () {
    expect(
      describeRow(DataKind.sales, {'date': '2026-11-20', 'branch': 'Uttara', 'product_code': 'NAPA500', 'quantity': '12'}),
      '2026-11-20 · Uttara · NAPA500 · 12 units',
    );
  });
}
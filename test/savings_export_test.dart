import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/features/savings/data/savings_export.dart';
import 'package:medivo/features/savings/data/savings_models.dart';

SavingsReport _report() => SavingsReport.fromJson({
      'ok': true,
      'generated_at': '2026-12-09T10:00:00+00:00',
      'days': 365,
      'exposure': {'expired': 50, 'd30': 100, 'd90': 200, 'over90': 300, 'recalled': 70},
      'by_branch': [
        {'name': 'Uttara, North', 'at_risk': 200, 'expired': 0},
      ],
      'by_medicine': [
        {'name': 'Napa 500mg', 'at_risk': 350, 'expired': 50},
      ],
      'plans': {'total': 2, 'approved': 1, 'estimated_saved': 600, 'orders_value': 150},
      'transfers': {'approved': 1, 'value': 1000},
      'outcomes': {
        'count': 1,
        'baseline': 1000,
        'plan': 400,
        'cycles': [
          {'label': 'Cycle A', 'baseline': 1000, 'plan': 400, 'created_at': '2026-11-20T08:00:00+00:00'},
        ],
      },
    });

void main() {
  test('special signs are replaced, plain letters stay', () {
    expect(asciiOnly('Napa · 500 → ok'), 'Napa - 500 -> ok');
    expect(asciiOnly('৳ 12'), '? 12');
    expect(asciiOnly('plain text 123'), 'plain text 123');
  });

  test('the CSV holds the numbers and quotes a name with a comma', () {
    final csv = buildSavingsCsv(_report(), 'Dhanmondi Pharmacy Chain');
    final lines = const LineSplitter().convert(csv);
    expect(lines.first, startsWith('MEDIVO savings report,Dhanmondi Pharmacy Chain'));
    expect(csv, contains('Recorded cycles,Saved (Tk),600.00'));
    expect(csv, contains('Approved plans (estimate),Estimated expiry loss avoided (Tk),600.00'));
    expect(csv, contains('Stock now,Expired on the shelf (Tk),50.00'));
    expect(csv, contains('Risk by branch,"Uttara, North",200.00'));
    expect(csv, contains('Cycle,Cycle A,without 1000.00; with 400.00; saved 600.00'));
    expect(csv.endsWith('\n'), isTrue);
  });

  test('the PDF is a real PDF file', () async {
    final bytes = await buildSavingsPdf(
      report: _report(),
      organisation: 'Dhanmondi Pharmacy Chain',
      generatedAt: DateTime.utc(2026, 12, 9, 10),
    );
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
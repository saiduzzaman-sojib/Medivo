import 'dart:typed_data';

import 'savings_models.dart';
import 'simple_pdf.dart';

/// Keeps text to plain letters, digits and signs. The built-in PDF font has no Bangla.
String asciiOnly(String s) {
  const swaps = {'·': '-', '→': '->', '–': '-', '—': '-', '’': "'", '‘': "'", '“': '"', '”': '"'};
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    if (r < 128) {
      b.write(ch);
    } else {
      b.write(swaps[ch] ?? '?');
    }
  }
  return b.toString();
}

String _money(double v) {
  final n = v.round();
  final digits = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
    b.write(digits[i]);
  }
  return 'Tk ${n < 0 ? '-' : ''}$b';
}

String _csvCell(String s) =>
    (s.contains(',') || s.contains('"') || s.contains('\n')) ? '"${s.replaceAll('"', '""')}"' : s;

/// The report as CSV, ready to paste into Excel.
String buildSavingsCsv(SavingsReport r, String organisation) {
  final lines = <List<String>>[
    ['MEDIVO savings report', organisation, ''],
    ['Period', r.periodLabel, ''],
    ['Created', r.generatedAt.toUtc().toIso8601String(), ''],
    ['', '', ''],
    ['Section', 'Item', 'Value'],
    ['Recorded cycles', 'Cycles recorded', '${r.outcomes.count}'],
    ['Recorded cycles', 'Expiry loss without the plan (Tk)', r.outcomes.baseline.toStringAsFixed(2)],
    ['Recorded cycles', 'Expiry loss with the plan (Tk)', r.outcomes.plan.toStringAsFixed(2)],
    ['Recorded cycles', 'Saved (Tk)', r.outcomes.saved.toStringAsFixed(2)],
    ['Approved plans (estimate)', 'Approved plans', '${r.plans.approved}'],
    ['Approved plans (estimate)', 'Estimated expiry loss avoided (Tk)', r.plans.estimatedSaved.toStringAsFixed(2)],
    ['Approved plans (estimate)', 'Orders suggested (Tk)', r.plans.ordersValue.toStringAsFixed(2)],
    ['Approved plans (estimate)', 'Approved transfers', '${r.transfers.approved}'],
    ['Approved plans (estimate)', 'Stock moved between branches (Tk)', r.transfers.value.toStringAsFixed(2)],
    ['Stock now', 'Expired on the shelf (Tk)', r.exposure.expired.toStringAsFixed(2)],
    ['Stock now', 'Expires within 30 days (Tk)', r.exposure.d30.toStringAsFixed(2)],
    ['Stock now', 'Expires in 31 to 90 days (Tk)', r.exposure.d90.toStringAsFixed(2)],
    ['Stock now', 'Expires after 90 days (Tk)', r.exposure.over90.toStringAsFixed(2)],
    ['Stock now', 'Recalled, kept apart (Tk)', r.exposure.recalled.toStringAsFixed(2)],
    for (final b in r.byBranch) ['Risk by branch', b.name, b.atRisk.toStringAsFixed(2)],
    for (final m in r.byMedicine) ['Risk by medicine', m.name, m.atRisk.toStringAsFixed(2)],
    for (final c in r.outcomes.cycles.reversed)
      ['Cycle', c.label, 'without ${c.baseline.toStringAsFixed(2)}; with ${c.plan.toStringAsFixed(2)}; saved ${c.saved.toStringAsFixed(2)}'],
  ];
  return '${lines.map((l) => l.map(_csvCell).join(',')).join('\n')}\n';
}

/// The report as a PDF the owner can keep and send.
Future<Uint8List> buildSavingsPdf({
  required SavingsReport report,
  required String organisation,
  required DateTime generatedAt,
}) async {
  final r = report;
  final y = generatedAt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final created = '${y.year}-${two(y.month)}-${two(y.day)} ${two(y.hour)}:${two(y.minute)}';

  final pdf = SimplePdf(documentTitle: 'MEDIVO savings report');
  pdf.bigTitle('MEDIVO savings report');
  pdf.paragraph(asciiOnly('$organisation - ${r.periodLabel} - created $created'));

  pdf.heading('Saved in recorded cycles');
  if (r.hasRealized) {
    pdf.line('Saved', _money(r.outcomes.saved), strong: true);
    pdf.line('Expiry loss without the plan', _money(r.outcomes.baseline));
    pdf.line('Expiry loss with the plan', _money(r.outcomes.plan));
    pdf.line('Less expiry loss', '${r.outcomes.savedPct}%');
    pdf.line('Cycles recorded', '${r.outcomes.count}');
  } else {
    pdf.paragraph('No cycle outcome has been recorded in this period yet.', size: 11, gray: 0);
  }

  pdf.heading('Approved plans (an estimate)');
  pdf.line('Approved plans', '${r.plans.approved} of ${r.plans.total}');
  pdf.line('Estimated expiry loss avoided', _money(r.plans.estimatedSaved), strong: true);
  pdf.line('Stock moved between branches (${r.transfers.approved} transfers)', _money(r.transfers.value));
  pdf.line('Orders suggested', _money(r.plans.ordersValue));
  pdf.gap(4);
  pdf.paragraph(
    'The estimate comes from the plan and assumes the forecast was right. '
    'The recorded cycles are the measured result.',
  );

  pdf.heading('Stock on the shelf now');
  pdf.line('Expired (${r.exposure.expiredBatches} batches)', _money(r.exposure.expired));
  pdf.line('Expires within 30 days (${r.exposure.d30Batches} batches)', _money(r.exposure.d30));
  pdf.line('Expires in 31 to 90 days (${r.exposure.d90Batches} batches)', _money(r.exposure.d90));
  pdf.line('Expires after 90 days', _money(r.exposure.over90));
  pdf.line('Recalled, kept apart', _money(r.exposure.recalled));

  if (r.byBranch.isNotEmpty) {
    pdf.heading('Where the risk is: branches');
    for (final b in r.byBranch) {
      pdf.line(b.name, _money(b.atRisk));
    }
  }
  if (r.byMedicine.isNotEmpty) {
    pdf.heading('Where the risk is: medicines');
    for (final m in r.byMedicine) {
      pdf.line(m.name, _money(m.atRisk));
    }
  }
  if (r.outcomes.cycles.isNotEmpty) {
    pdf.heading('Recorded cycles');
    for (final c in r.outcomes.cycles.reversed) {
      pdf.line(c.label, '${_money(c.baseline)} to ${_money(c.plan)} (-${c.savedPct}%)');
    }
  }

  pdf.gap(14);
  pdf.paragraph('Risk means stock that is expired or expires within 90 days, valued at quantity times unit price.');
  return pdf.build();
}
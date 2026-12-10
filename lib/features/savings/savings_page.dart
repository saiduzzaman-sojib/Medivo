import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:medivo/features/overview/widgets/charts.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/network/error_text.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/medivo_card.dart';
import '../../shared/widgets/status_chip.dart';
import '../overview/widgets/overview_cards.dart';
import '../stock/widgets/stock_style.dart';
import 'data/savings_access.dart';
import 'data/savings_export.dart';
import 'data/savings_models.dart';
import 'data/savings_repository.dart';
import 'savings_providers.dart';

class SavingsPage extends ConsumerWidget {
  const SavingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final user = ref.watch(authControllerProvider).user;
    void close() => context.canPop() ? context.pop() : context.go('/home');

    if (!canViewSavings(user)) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Savings report'),
          leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: close),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Your role cannot view the savings report.'),
          ),
        ),
      );
    }

    final days = ref.watch(savingsDaysProvider);
    final async = ref.watch(savingsReportProvider);
    final report = async.valueOrNull;
    final org = user?.tenantName ?? '';

    Future<void> savePdf(SavingsReport r) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        final bytes = await buildSavingsPdf(report: r, organisation: org, generatedAt: DateTime.now());
        final saved = await FilePicker.platform.saveFile(
          dialogTitle: 'Save the savings report',
          fileName: 'medivo-savings-report.pdf',
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (saved != null) messenger.showSnackBar(const SnackBar(content: Text('PDF saved')));
      } catch (_) {
        messenger.showSnackBar(const SnackBar(content: Text('Could not create the PDF.')));
      }
    }

    Future<void> copyCsv(SavingsReport r) async {
      final messenger = ScaffoldMessenger.of(context);
      await Clipboard.setData(ClipboardData(text: buildSavingsCsv(r, org)));
      messenger.showSnackBar(const SnackBar(content: Text('Report copied as CSV. Paste it into Excel.')));
    }

    Widget period(String label, int value) => ChoiceChip(
          label: Text(label),
          selected: days == value,
          onSelected: (_) => ref.read(savingsDaysProvider.notifier).state = value,
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Savings report'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: close),
        actions: [
          IconButton(
            tooltip: 'Save as PDF',
            icon: const Icon(Icons.picture_as_pdf_rounded),
            onPressed: report == null ? null : () => savePdf(report),
          ),
          IconButton(
            tooltip: 'Copy as CSV',
            icon: const Icon(Icons.table_chart_rounded),
            onPressed: report == null ? null : () => copyCsv(report),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(savingsReportProvider);
                try {
                  await ref.read(savingsReportProvider.future);
                } catch (_) {}
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text('What is MEDIVO saving you?',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('Recorded results and estimates are shown apart, so you can trust each number.',
                      style: TextStyle(color: c.muted, height: 1.4)),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [period('30 days', 30), period('90 days', 90), period('1 year', 365), period('All time', 3650)],
                  ),
                  const SizedBox(height: 16),
                  async.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => MedivoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ErrorBanner(e is SavingsRefused ? e.message : describeError(e)),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => ref.invalidate(savingsReportProvider),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                    data: (r) => _ReportBody(report: r),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody({required this.report});

  final SavingsReport report;

  Widget _pill(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
          ],
        ),
      );

  Widget _bar(MedivoColors c, String label, double value, double max, Color color, {String? note}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
                Text(formatTaka(value), style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: LinearProgressIndicator(
                value: max <= 0 ? 0 : (value / max).clamp(0.0, 1.0),
                minHeight: 9,
                color: color,
                backgroundColor: c.raised,
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(note, style: TextStyle(color: c.muted, fontSize: 12)),
              ),
          ],
        ),
      );

  Widget _line(MedivoColors c, String label, String value, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: Text(label, style: TextStyle(color: c.muted))),
            Expanded(
              flex: 4,
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w700)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.mc;
    final r = report;
    final e = r.exposure;

    final heroTitle = r.hasRealized ? 'Saved in recorded cycles' : 'Estimated saving from approved plans';
    final heroValue = r.hasRealized ? r.outcomes.saved : r.plans.estimatedSaved;
    final heroNote = r.hasRealized
        ? '${r.outcomes.savedPct}% less expiry loss than without the plan · ${r.outcomes.count} cycle${r.outcomes.count == 1 ? '' : 's'}'
        : (r.plans.approved == 0
            ? 'No plan is approved in this period yet.'
            : '${r.plans.approved} approved plan${r.plans.approved == 1 ? '' : 's'}. Record each cycle outcome in the Plan tab to confirm the saving.');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: MedivoColors.hero, borderRadius: BorderRadius.circular(22)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(heroTitle,
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                  ),
                  StatusChip(label: r.hasRealized ? 'Recorded' : 'Estimate', color: Colors.white),
                ],
              ),
              const SizedBox(height: 6),
              Text(formatTaka(heroValue),
                  style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w800, height: 1.1)),
              const SizedBox(height: 4),
              Text(heroNote, style: const TextStyle(color: Colors.white70, height: 1.35)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _pill('Expired on the shelf', formatTaka(e.expired)),
                  _pill('Expires within 90 days', formatTaka(e.atRisk90)),
                  _pill('Moved between branches', formatTaka(r.transfers.value)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('Stock value by expiry', subtitle: 'What is on the shelf now. Quantity times unit price.'),
              const SizedBox(height: 14),
              _bar(c, 'Expired', e.expired, e.biggest, c.danger, note: '${e.expiredBatches} batches'),
              _bar(c, 'Within 30 days', e.d30, e.biggest, c.warning, note: '${e.d30Batches} batches'),
              _bar(c, '31 to 90 days', e.d90, e.biggest, c.secondary, note: '${e.d90Batches} batches'),
              _bar(c, 'Over 90 days', e.over90, e.biggest, c.primary),
              if (e.recalled > 0)
                Text('Recalled stock, kept apart: ${formatTaka(e.recalled)}',
                    style: TextStyle(color: c.muted, fontSize: 12.5)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('Where the risk is', subtitle: 'Expired plus expiring within 90 days. Biggest first.'),
              const SizedBox(height: 14),
              if (r.byBranch.isEmpty && r.byMedicine.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text('Nothing is expired or close to expiry.', style: TextStyle(color: c.muted)),
                  ),
                ),
              if (r.byBranch.isNotEmpty) ...[
                Text('By branch', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                for (final b in r.byBranch)
                  _bar(c, b.name, b.atRisk, r.byBranch.first.atRisk, c.warning,
                      note: b.expired > 0 ? '${formatTaka(b.expired)} already expired' : null),
              ],
              if (r.byMedicine.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('By medicine', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                for (final m in r.byMedicine)
                  _bar(c, m.name, m.atRisk, r.byMedicine.first.atRisk, c.secondary,
                      note: m.expired > 0 ? '${formatTaka(m.expired)} already expired' : null),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle('Plans and transfers', subtitle: r.periodLabel),
              const SizedBox(height: 8),
              _line(c, 'Plans made', '${r.plans.total}'),
              _line(c, 'Plans approved', '${r.plans.approved}'),
              _line(c, 'Estimated expiry loss avoided', formatTaka(r.plans.estimatedSaved), strong: true),
              _line(c, 'Stock moved between branches (${r.transfers.approved} approved transfers)',
                  formatTaka(r.transfers.value)),
              _line(c, 'Orders suggested in approved plans', formatTaka(r.plans.ordersValue)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle('Recorded cycles', subtitle: 'Expiry loss without the plan compared with the plan.'),
              const SizedBox(height: 14),
              if (r.outcomes.cycles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text(
                      'No cycle outcome is recorded in this period yet.\nThe pharmacist records one in the Plan tab, Outcomes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted, height: 1.4),
                    ),
                  ),
                ),
              for (final cy in r.outcomes.cycles.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(cy.label, style: const TextStyle(fontWeight: FontWeight.w700))),
                          StatusChip(label: '-${cy.savedPct}%', color: c.primary),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: LinearProgressIndicator(
                          value: 1,
                          minHeight: 9,
                          color: c.danger,
                          backgroundColor: c.raised,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: LinearProgressIndicator(
                          value: cy.baseline <= 0 ? 0 : (cy.plan / cy.baseline).clamp(0.0, 1.0),
                          minHeight: 9,
                          color: c.primary,
                          backgroundColor: c.raised,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('${formatTaka(cy.baseline)} → ${formatTaka(cy.plan)} · ${formatDate(cy.createdAt)}',
                          style: TextStyle(color: c.muted, fontSize: 12.5)),
                    ],
                  ),
                ),
              if (r.outcomes.cycles.isNotEmpty)
                Wrap(
                  spacing: 14,
                  children: [
                    LegendDot(color: c.danger, label: 'Without the plan'),
                    LegendDot(color: c.primary, label: 'With the plan'),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Text(
            'How to read this: the recorded cycles are measured results that the pharmacist entered. '
            'The approved-plan figure is an estimate that assumes the forecast was right. '
            'Risk means stock that is expired or expires within 90 days.',
            style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.45),
          ),
        ),
      ],
    );
  }
}
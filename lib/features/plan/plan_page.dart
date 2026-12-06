import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:medivo/core/auth/auth_controller.dart';
import 'package:medivo/core/theme/app_colors.dart';
import 'package:medivo/features/plan/data/plan_providers.dart';
import 'package:medivo/features/plan/widgets/plan_cards.dart';
import 'package:medivo/features/plan/widgets/plan_tabs.dart';
import 'package:medivo/features/plan/widgets/restricted_plan_view.dart';
import 'package:medivo/features/security/audit_controller.dart';
import 'package:medivo/features/stock/stock_controller.dart';
import 'package:medivo/features/stock/widgets/stock_style.dart';
import 'package:medivo/shared/widgets/medivo_card.dart';

class PlanPage extends ConsumerWidget {
  const PlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const SizedBox.shrink();

    final stock = ref.watch(stockControllerProvider);
    final data = stock.valueOrNull;
    final plans = ref.watch(plansProvider);
    final selected = ref.watch(selectedPlanProvider);
    final tab = ref.watch(planTabProvider);

    Future<void> reload() async {
      ref.invalidate(plansProvider);
      ref.invalidate(transfersProvider);
      ref.invalidate(outcomesProvider);
      ref.invalidate(branchTransfersProvider);
      ref.invalidate(auditControllerProvider);
      ref.invalidate(stockControllerProvider);
      try {
        // Wait for the new stock so the pull-to-refresh spinner stops at the right time.
        await ref.read(stockControllerProvider.future);
      } catch (_) {}
    }

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Expiry-aware plan',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          'First-expiry-first-out. Expired stock is excluded. Whole packs only. Medicines are never swapped for similar names.',
          style: TextStyle(color: c.muted, height: 1.4),
        ),
        const SizedBox(height: 18),
      ],
    );

    Widget loadError(String text) => MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ErrorBanner(text),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: reload, child: const Text('Try again')),
            ],
          ),
        );

    const loading = Padding(
      padding: EdgeInsets.all(40),
      child: Center(child: CircularProgressIndicator()),
    );

    Widget content;
    if (data == null) {
      content = stock.isLoading ? loading : loadError('Could not load stock. Check your connection.');
    } else if (!user.allBranches) {
      // A person who works with some branches only does not see whole-chain plans.
      content = RestrictedPlanView(user: user, data: data);
    } else {
      content = plans.when(
        loading: () => loading,
        error: (_, __) => loadError('Could not load plans. Check your connection.'),
        data: (list) {
          final plan = selected.valueOrNull;
          if (plan == null) {
            return MedivoCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text('No plan yet. Generate one above.',
                      style: TextStyle(color: c.muted)),
                ),
              ),
            );
          }

          Widget tabBody;
          switch (tab) {
            case PlanTab.orders:
              tabBody = OrdersTab(plan: plan, data: data);
            case PlanTab.transfers:
              tabBody = TransfersTab(plan: plan, data: data);
            case PlanTab.recalls:
              tabBody = RecallsTab(data: data);
            case PlanTab.outcomes:
              tabBody = OutcomesTab(plan: plan);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PlanPicker(plans: list, selected: plan),
              const SizedBox(height: 14),
              PlanHero(plan: plan),
              const SizedBox(height: 14),
              ApprovalCard(plan: plan),
              const SizedBox(height: 14),
              // Each label shrinks to fit its segment instead of wrapping onto two lines.
              SegmentedButton<PlanTab>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                ),
                segments: [
                  for (final t in PlanTab.values)
                    ButtonSegment(
                      value: t,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(t.label, maxLines: 1, softWrap: false),
                      ),
                    ),
                ],
                selected: {tab},
                onSelectionChanged: (s) => ref.read(planTabProvider.notifier).state = s.first,
              ),
              const SizedBox(height: 14),
              tabBody,
            ],
          );
        },
      );
    }

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          header,
          // Generating a plan covers every branch, so it is for head office only.
          if (user.allBranches) ...[
            const GenerateCard(),
            const SizedBox(height: 14),
          ],
          content,
        ],
      ),
    );
  }
}
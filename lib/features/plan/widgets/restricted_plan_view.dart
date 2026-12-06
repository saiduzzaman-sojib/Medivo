import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/app_user.dart';
import '../../../core/models/role.dart';
import '../../../core/network/error_text.dart';
import '../../../core/network/rpc_result.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/medivo_card.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../overview/widgets/overview_cards.dart';
import '../../security/audit_controller.dart';
import '../../stock/data/stock_models.dart';
import '../../stock/stock_controller.dart';
import '../../stock/widgets/stock_style.dart';
import '../data/plan_models.dart';

/// Transfers the database lets this person see (the ones that touch their branches).
final branchTransfersProvider = FutureProvider.autoDispose<List<TransferRecord>>((ref) async {
  final rows = await ref
      .watch(supabaseClientProvider)
      .from('transfers')
      .select()
      .order('created_at', ascending: false)
      .limit(50);
  return [for (final r in rows) TransferRecord.fromJson(Map<String, dynamic>.from(r))];
});

/// What the Plan tab shows to someone who works with some branches only.
/// Plans, orders and approvals cover every branch, so head office handles them.
class RestrictedPlanView extends ConsumerWidget {
  const RestrictedPlanView({super.key, required this.user, required this.data});

  final AppUser user;
  final StockData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final async = ref.watch(branchTransfersProvider);
    final meds = {for (final m in data.medicines) m.id: m};
    final branchNames = {for (final b in data.branches) b.id: b.name};
    final batches = {for (final i in data.items) i.id: i.batchCode};
    final canDecide = user.can(Permission.approveTransfer);

    Future<void> decide(TransferRecord t, bool approve) async {
      RpcResult r;
      try {
        r = RpcResult.fromRaw(await ref.read(supabaseClientProvider).rpc(
          'decide_transfer',
          params: {'p_transfer': t.id, 'p_approve': approve},
        ));
      } catch (e) {
        r = RpcResult(ok: false, status: 500, message: describeError(e));
      }
      ref.invalidate(branchTransfersProvider);
      ref.invalidate(stockControllerProvider);
      ref.invalidate(auditControllerProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(r.ok
              ? (approve ? 'Transfer approved' : 'Transfer rejected')
              : r.userMessage),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your branches', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final b in user.branches) StatusChip(label: b.name, color: c.primary),
                  if (user.branches.isEmpty)
                    Text('No branch is assigned yet. Ask your administrator.',
                        style: TextStyle(color: c.warning)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Plans, orders and approvals cover every branch, so head office handles them. '
                'Below are the transfers that involve your branches.',
                style: TextStyle(color: c.muted, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MedivoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardTitle(
                'Transfers for your branches',
                subtitle: 'The branch that sends the stock approves or rejects the transfer.',
              ),
              const SizedBox(height: 6),
              async.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, __) => const ErrorBanner('Could not load transfers.'),
                data: (list) {
                  if (list.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text('No transfers involve your branches.',
                            style: TextStyle(color: c.muted)),
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final t in list)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${t.quantity} × ${meds[t.medicineId]?.name ?? 'Medicine'}',
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${branchNames[t.fromBranchId] ?? 'Another branch'} → '
                                      '${branchNames[t.toBranchId] ?? 'Another branch'}'
                                      '${batches[t.batchId] == null ? '' : ' · batch ${batches[t.batchId]}'}',
                                      style: TextStyle(color: c.muted, fontSize: 12.5),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (t.state != 'pending')
                                StatusChip(
                                  label: t.state == 'approved' ? 'Approved' : 'Rejected',
                                  color: t.state == 'approved' ? c.primary : c.danger,
                                )
                              else if (canDecide && user.canSeeBranch(t.fromBranchId))
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                                      onPressed: () => decide(t, false),
                                      child: const Text('Reject'),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton(
                                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                                      onPressed: () => decide(t, true),
                                      child: const Text('Approve'),
                                    ),
                                  ],
                                )
                              else
                                StatusChip(
                                  label: 'Waiting for ${branchNames[t.fromBranchId] ?? 'the sending branch'}',
                                  color: c.warning,
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
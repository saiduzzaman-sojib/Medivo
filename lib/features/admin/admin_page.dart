import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/models/admin_access.dart';
import '../../core/models/role.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/medivo_card.dart';
import '../../shared/widgets/status_chip.dart';
import '../overview/widgets/overview_cards.dart';
import '../stock/data/stock_models.dart';
import '../stock/widgets/stock_style.dart';
import 'admin_providers.dart';
import 'data/admin_models.dart';
import 'widgets/admin_sheets.dart';

class AdminPage extends ConsumerWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const SizedBox.shrink();

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Administration',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Set up your people, branches and medicines. Every change is written to the audit log.',
            style: TextStyle(color: c.muted, height: 1.4)),
        const SizedBox(height: 18),
      ],
    );

    if (!canAdminister(user)) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          header,
          MedivoCard(
            child: Row(
              children: [
                Icon(Icons.lock_rounded, color: c.muted),
                const SizedBox(width: 12),
                const Expanded(child: Text('Your role cannot use administration.')),
              ],
            ),
          ),
        ],
      );
    }

    final tab = ref.watch(adminTabProvider);
    final canPeople = user.can(Permission.managePeople);
    final canBranches = user.can(Permission.manageBranches);
    final canMedicines = user.can(Permission.manageMedicines);

    Widget body;
    switch (tab) {
      case AdminTab.people:
        body = canPeople
            ? const _PeopleTab()
            : const MedivoCard(child: Text('Your role cannot manage people.'));
      case AdminTab.branches:
        body = canBranches
            ? const _BranchesTab()
            : const MedivoCard(child: Text('Your role cannot manage branches.'));
      case AdminTab.medicines:
        body = canMedicines
            ? const _MedicinesTab()
            : const MedivoCard(child: Text('Your role cannot manage medicines.'));
    }

    return RefreshIndicator(
      onRefresh: () async {
        refreshAdmin(ref);
        try {
          await ref.read(peopleProvider.future);
        } catch (_) {}
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          header,
          SegmentedButton<AdminTab>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
            ),
            segments: [
              for (final t in AdminTab.values)
                ButtonSegment(
                  value: t,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(t.label, maxLines: 1, softWrap: false),
                  ),
                ),
            ],
            selected: {tab},
            onSelectionChanged: (s) => ref.read(adminTabProvider.notifier).state = s.first,
          ),
          const SizedBox(height: 14),
          body,
        ],
      ),
    );
  }
}

Widget _loading() => const Padding(
      padding: EdgeInsets.all(32),
      child: Center(child: CircularProgressIndicator()),
    );

Widget _row(BuildContext context, {required Widget content, Widget? trailing, VoidCallback? onTap}) {
  final c = context.mc;
  return InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: Row(
        children: [
          Expanded(child: content),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ people

class _PeopleTab extends ConsumerWidget {
  const _PeopleTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final people = ref.watch(peopleProvider);
    final branches = ref.watch(adminBranchesProvider).valueOrNull ?? const <Branch>[];
    final names = {for (final b in branches) b.id: b.name};

    String access(PersonRecord p) {
      if (p.allBranches) return 'All branches';
      if (p.branchIds.isEmpty) return 'No branch';
      return p.branchIds.map((id) => names[id] ?? 'a branch').join(', ');
    }

    return MedivoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            'People',
            subtitle:
                'Create the sign-in account in Supabase first (Authentication, Users). Then add the person here with a role.',
            trailing: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => showPersonSheet(context, branches: branches),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Add'),
            ),
          ),
          const SizedBox(height: 6),
          people.when(
            loading: _loading,
            error: (_, __) => const ErrorBanner('Could not load people. Check your connection.'),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('No people yet.', style: TextStyle(color: c.muted))),
                );
              }
              return Column(
                children: [
                  for (final p in list)
                    _row(
                      context,
                      onTap: () => showPersonSheet(context, person: p, branches: branches),
                      content: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${p.name}${p.isMe ? ' (you)' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(p.email, style: TextStyle(color: c.muted, fontSize: 12.5)),
                          const SizedBox(height: 2),
                          Text(access(p), style: TextStyle(color: c.muted, fontSize: 12.5)),
                        ],
                      ),
                      trailing: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          StatusChip(label: p.roleLabel, color: c.secondary),
                          if (!p.active) ...[
                            const SizedBox(height: 6),
                            StatusChip(label: 'Not active', color: c.danger),
                          ],
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- branches

class _BranchesTab extends ConsumerWidget {
  const _BranchesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final branches = ref.watch(adminBranchesProvider);
    return MedivoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            'Branches',
            subtitle: 'Tap a branch to rename it. Names must match the branch column of your sales files.',
            trailing: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => showBranchSheet(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add'),
            ),
          ),
          const SizedBox(height: 6),
          branches.when(
            loading: _loading,
            error: (_, __) => const ErrorBanner('Could not load branches. Check your connection.'),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('No branches yet.', style: TextStyle(color: c.muted))),
                );
              }
              return Column(
                children: [
                  for (final b in list)
                    _row(
                      context,
                      onTap: () => showBranchSheet(context, branch: b),
                      content: Row(
                        children: [
                          Icon(Icons.storefront_rounded, color: c.primary, size: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- medicines

class _MedicinesTab extends ConsumerWidget {
  const _MedicinesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final medicines = ref.watch(adminMedicinesProvider);
    return MedivoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            'Medicines',
            subtitle: 'Pack size and price drive the plan. The code is what your sales files use.',
            trailing: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => showMedicineSheet(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add'),
            ),
          ),
          const SizedBox(height: 6),
          medicines.when(
            loading: _loading,
            error: (_, __) => const ErrorBanner('Could not load medicines. Check your connection.'),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('No medicines yet.', style: TextStyle(color: c.muted))),
                );
              }
              return Column(
                children: [
                  for (final m in list)
                    _row(
                      context,
                      onTap: () => showMedicineSheet(context, medicine: m),
                      content: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            '${m.productCode} · pack of ${m.packSize} · ৳${m.unitPrice.toStringAsFixed(2)} each · lead ${m.leadTimeDays} days',
                            style: TextStyle(color: c.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                      trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
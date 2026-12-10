import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/models/admin_access.dart';
import '../../core/models/app_user.dart';
import '../../core/security/app_lock.dart';
import '../../core/security/biometric_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_controller.dart';
import '../../shared/widgets/medivo_logo.dart';
import '../../shared/widgets/status_chip.dart';
import '../import/data/import_access.dart';
import '../savings/data/savings_access.dart';
import 'offline_banner.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon, this.branch, {this.adminOnly = false});
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Which branch of the router this tab opens.
  final int branch;
  final bool adminOnly;
}

const _allDests = <_Dest>[
  _Dest('Overview', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 0),
  _Dest('Stock', Icons.inventory_2_outlined, Icons.inventory_2_rounded, 1),
  _Dest('Forecast', Icons.show_chart_rounded, Icons.show_chart_rounded, 2),
  _Dest('Plan', Icons.fact_check_outlined, Icons.fact_check_rounded, 3),
  _Dest('Security', Icons.shield_outlined, Icons.shield_rounded, 4),
  _Dest('Admin', Icons.admin_panel_settings_outlined, Icons.admin_panel_settings_rounded, 5,
      adminOnly: true),
];

/// Phone: bottom NavigationBar. Tablet, desktop and web: NavigationRail.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(appLockProvider).offer) _offerBiometric();
    });
  }

  Future<void> _offerBiometric() async {
    if (_asking || !mounted) return;
    _asking = true;
    final notifier = ref.read(appLockProvider.notifier);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn on biometric unlock?'),
        content: const Text(
          'Use Face ID, your fingerprint or the phone passcode to reopen MEDIVO quickly after it locks. '
          'You can change this later from the account menu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (!mounted) {
      _asking = false;
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (yes == true) {
      final r = await notifier.setEnabled(true);
      if (r == BiometricOutcome.success) {
        messenger.showSnackBar(const SnackBar(content: Text('Biometric unlock is on')));
      } else {
        // Do not ask again this time, but do not stop asking for good either.
        notifier.dismissOffer(remember: false);
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(r.message ?? 'Biometric unlock could not be turned on.'),
          ),
        );
      }
    } else {
      notifier.dismissOffer();
    }
    _asking = false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppLockState>(appLockProvider, (prev, next) {
      if (next.offer && !(prev?.offer ?? false)) _offerBiometric();
    });

    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const SizedBox.shrink();

    final shell = widget.shell;
    final c = context.mc;
    final wide = MediaQuery.sizeOf(context).width >= 860;

    final dests = [
      for (final d in _allDests)
        if (!d.adminOnly || canAdminister(user)) d,
    ];
    final found = dests.indexWhere((d) => d.branch == shell.currentIndex);
    final selected = found < 0 ? 0 : found;
    void go(int i) {
      final branch = dests[i].branch;
      shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
    }

    final header = _Header(user: user, showBrand: !wide);

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: selected,
              onDestinationSelected: go,
              labelType: NavigationRailLabelType.all,
              backgroundColor: c.surface,
              indicatorColor: c.raised,
              leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: MedivoLogo(size: 44),
              ),
              destinations: [
                for (final d in dests)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon, color: c.primary),
                    label: Text(d.label),
                  ),
              ],
            ),
            VerticalDivider(width: 1, color: c.line),
            Expanded(
              child: Column(
                children: [header, const OfflineBanner(), Expanded(child: shell)],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [header, const OfflineBanner(), Expanded(child: shell)],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: go,
        destinations: [
          for (final d in dests)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selectedIcon, color: c.primary),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.user, required this.showBrand});

  final AppUser user;
  final bool showBrand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.mc;
    final lock = ref.watch(appLockProvider);
    final mode = ref.watch(themeModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
      child: Row(
        children: [
          if (showBrand) ...[
            const MedivoLogo(size: 36),
            const SizedBox(width: 10),
            const Text('MEDIVO',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: 1.2)),
          ] else
            Text(user.tenantName, style: TextStyle(color: c.muted, fontWeight: FontWeight.w600)),
          const Spacer(),
          StatusChip(label: user.role.label, color: c.secondary),
          const SizedBox(width: 10),
          PopupMenuButton<String>(
            tooltip: 'Account',
            color: c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (v) async {
              final lockCtl = ref.read(appLockProvider.notifier);
              final theme = ref.read(themeModeProvider.notifier);
              if (v == 'out') {
                ref.read(authControllerProvider.notifier).signOut();
              } else if (v == 'lock') {
                lockCtl.lock();
              } else if (v == 'import') {
                context.push('/import');
              } else if (v == 'savings') {
                context.push('/savings');
              } else if (v == 'theme_dark') {
                theme.set(ThemeMode.dark);
              } else if (v == 'theme_light') {
                theme.set(ThemeMode.light);
              } else if (v == 'theme_system') {
                theme.set(ThemeMode.system);
              } else if (v == 'bio') {
                final wasOn = lock.enabled;
                final r = await lockCtl.setEnabled(!wasOn);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 5),
                    content: Text(
                      r == BiometricOutcome.success
                          ? (wasOn ? 'Biometric unlock is off' : 'Biometric unlock is on')
                          : (r.message ?? 'Biometric unlock could not be changed.'),
                    ),
                  ),
                );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name, style: TextStyle(color: c.ink, fontWeight: FontWeight.w800)),
                    Text(user.email, style: TextStyle(color: c.muted, fontSize: 12)),
                    Text('${user.tenantName} · ${user.branchSummary}',
                        style: TextStyle(color: c.muted, fontSize: 12)),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              if (canViewSavings(user))
                const PopupMenuItem<String>(value: 'savings', child: Text('Savings report')),
              if (canImportAnything(user))
                const PopupMenuItem<String>(value: 'import', child: Text('Import data')),
              if (lock.available)
                CheckedPopupMenuItem<String>(
                  value: 'bio',
                  checked: lock.enabled,
                  child: const Text('Biometric unlock'),
                ),
              PopupMenuItem<String>(
                enabled: false,
                height: 30,
                child: Text('Appearance',
                    style: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              CheckedPopupMenuItem<String>(
                value: 'theme_dark',
                checked: mode == ThemeMode.dark,
                child: const Text('Dark'),
              ),
              CheckedPopupMenuItem<String>(
                value: 'theme_light',
                checked: mode == ThemeMode.light,
                child: const Text('Light'),
              ),
              CheckedPopupMenuItem<String>(
                value: 'theme_system',
                checked: mode == ThemeMode.system,
                child: const Text('Match device'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(value: 'lock', child: Text('Lock now')),
              const PopupMenuItem<String>(value: 'out', child: Text('Sign out')),
            ],
            child: CircleAvatar(
              radius: 20,
              backgroundColor: c.secondary,
              child: Text(user.initials,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
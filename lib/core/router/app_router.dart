import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/admin_page.dart';
import '../../features/auth/lock_page.dart';
import '../../features/auth/login_page.dart';
import '../../features/auth/mfa_page.dart';
import '../../features/auth/splash_page.dart';
import '../../features/forecast/forecast_page.dart';
import '../../features/home/home_shell.dart';
import '../../features/home/overview_page.dart';
import '../../features/import/data/import_mapping.dart';
import '../../features/import/import_page.dart';
import '../../features/plan/plan_page.dart';
import '../../features/savings/data/savings_access.dart';
import '../../features/savings/savings_page.dart';
import '../../features/security/security_page.dart';
import '../../features/stock/stock_page.dart';
import '../../features/stock/validate_stock_page.dart';
import '../auth/auth_controller.dart';
import '../models/admin_access.dart';
import '../models/role.dart';
import '../security/app_lock.dart';

/// Decides where a person must be, based on how far they got in signing in
/// and whether the app is locked. A pure function, so it is easy to test.
String? redirectFor(AuthState auth, String location, {bool locked = false}) {
  if (auth.initializing) return location == '/splash' ? null : '/splash';
  switch (auth.stage) {
    case AuthStage.signedOut:
      return location == '/login' ? null : '/login';
    case AuthStage.needsMfaSetup:
    case AuthStage.needsMfaChallenge:
      return location == '/mfa' ? null : '/mfa';
    case AuthStage.ready:
      if (locked) return location == '/locked' ? null : '/locked';
      // The Admin tab exists only for people who may administer.
      if (location == '/admin' && !canAdminister(auth.user)) return '/home';
      // The savings report adds up every branch, so it is for head-office people.
      if (location == '/savings' && !canViewSavings(auth.user)) return '/home';
      // Only people who may validate stock can open the shelf-count page.
      if (location == '/validate-stock' && !(auth.user?.can(Permission.validateStock) ?? false)) {
        return '/stock';
      }
      if (const {'/login', '/splash', '/mfa', '/locked'}.contains(location)) {
        return '/home';
      }
      return null;
  }
}

/// Re-runs the router redirect whenever sign-in or lock state changes.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    ref.listen<AuthState>(authControllerProvider, (_, __) => notifyListeners());
    ref.listen<AppLockState>(appLockProvider, (_, __) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) => redirectFor(
      ref.read(authControllerProvider),
      state.matchedLocation,
      locked: ref.read(appLockProvider).locked,
    ),
    routes: [
      GoRoute(path: '/splash', builder: (context, state) => const SplashPage()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(path: '/mfa', builder: (context, state) => const MfaPage()),
      GoRoute(path: '/locked', builder: (context, state) => const LockPage()),
      // Full-screen pages, outside the tabs.
      GoRoute(
        path: '/import',
        builder: (context, state) =>
            ImportPage(initialKind: state.extra is DataKind ? state.extra as DataKind : null),
      ),
      GoRoute(path: '/savings', builder: (context, state) => const SavingsPage()),
      GoRoute(path: '/validate-stock', builder: (context, state) => const ValidateStockPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (context, state) => const OverviewPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/stock', builder: (context, state) => const StockPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/forecast', builder: (context, state) => const ForecastPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/plan', builder: (context, state) => const PlanPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/security', builder: (context, state) => const SecurityPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/admin', builder: (context, state) => const AdminPage()),
          ]),
        ],
      ),
    ],
  );
});
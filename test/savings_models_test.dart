import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/auth/auth_controller.dart';
import 'package:medivo/core/models/app_user.dart';
import 'package:medivo/core/router/app_router.dart';
import 'package:medivo/features/savings/data/savings_access.dart';
import 'package:medivo/features/savings/data/savings_models.dart';

Map<String, dynamic> _json() => {
      'ok': true,
      'generated_at': '2026-12-09T10:00:00+00:00',
      'days': 365,
      'exposure': {
        'expired': 50, 'd30': 100, 'd90': 200, 'over90': 300, 'recalled': 70,
        'expired_batches': 1, 'd30_batches': 1, 'd90_batches': 1,
      },
      'by_branch': [
        {'name': 'Sav B2', 'at_risk': 200, 'expired': 0},
        {'name': 'Sav B1', 'at_risk': 150, 'expired': 50},
      ],
      'by_medicine': [
        {'name': 'Savings test 10mg', 'at_risk': 350, 'expired': 50},
      ],
      'plans': {'total': 2, 'approved': 1, 'estimated_saved': 600, 'estimated_before': 1000, 'orders_value': 150},
      'transfers': {'approved': 1, 'value': 1000},
      'outcomes': {
        'count': 2,
        'baseline': 1500,
        'plan': 700,
        'cycles': [
          {'label': 'Cycle B', 'baseline': 500, 'plan': 300, 'created_at': '2026-12-02T08:00:00+00:00'},
          {'label': 'Cycle A', 'baseline': 1000, 'plan': 400, 'created_at': '2026-11-20T08:00:00+00:00'},
        ],
      },
    };

AppUser _user({required bool all, List<String> permissions = const ['view_overview']}) => AppUser.fromAccess({
      'user_id': 'u1',
      'full_name': 'Test Person',
      'tenant_id': 't1',
      'tenant_name': 'Chain',
      'role': 'purchaser',
      'permissions': permissions,
      'all_branches': all,
      'branches': const [],
    }, email: 't@medivo.test');

void main() {
  test('the server answer is read into numbers', () {
    final r = SavingsReport.fromJson(_json());
    expect(r.days, 365);
    expect(r.periodLabel, 'Last 365 days');
    expect(r.exposure.expired, 50);
    expect(r.exposure.atRisk90, 300);
    expect(r.exposure.biggest, 300);
    expect(r.exposure.recalled, 70);
    expect(r.byBranch.first.name, 'Sav B2');
    expect(r.byBranch.last.expired, 50);
    expect(r.plans.estimatedSaved, 600);
    expect(r.plans.ordersValue, 150);
    expect(r.transfers.value, 1000);
  });

  test('recorded cycles give the measured saving and its percent', () {
    final r = SavingsReport.fromJson(_json());
    expect(r.hasRealized, isTrue);
    expect(r.outcomes.saved, 800);
    expect(r.outcomes.savedPct, 53);
    expect(r.outcomes.cycles.first.savedPct, 40);
    expect(r.outcomes.cycles.last.saved, 600);
  });

  test('an empty or partial answer does not crash', () {
    final r = SavingsReport.fromJson({'ok': true});
    expect(r.hasRealized, isFalse);
    expect(r.exposure.biggest, 0);
    expect(r.byBranch, isEmpty);
    expect(r.outcomes.savedPct, 0);
    expect(SavedCycle.fromJson({'label': 'x', 'baseline': 0, 'plan': 0}).savedPct, 0);
  });

  test('the longest period is called All time', () {
    final r = SavingsReport.fromJson({..._json(), 'days': 3650});
    expect(r.periodLabel, 'All time');
  });

  test('only people who see every branch and may view the overview can open it', () {
    expect(canViewSavings(null), isFalse);
    expect(canViewSavings(_user(all: true)), isTrue);
    expect(canViewSavings(_user(all: false)), isFalse);
    expect(canViewSavings(_user(all: true, permissions: const [])), isFalse);
  });

  test('the route is closed to everyone else', () {
    final limited = AuthState(user: _user(all: false), stage: AuthStage.ready);
    final head = AuthState(user: _user(all: true), stage: AuthStage.ready);
    expect(redirectFor(limited, '/savings'), '/home');
    expect(redirectFor(head, '/savings'), isNull);
  });
}
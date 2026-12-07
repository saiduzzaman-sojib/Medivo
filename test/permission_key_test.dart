import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/models/permission_key.dart';
import 'package:medivo/core/models/permissions.dart';
import 'package:medivo/core/models/role.dart';

void main() {
  test('permission keys match the database names', () {
    expect(Permission.approveTransfer.key, 'approve_transfer');
    expect(Permission.viewOverview.key, 'view_overview');
    expect(Permission.manualForecast.key, 'manual_forecast');
    expect(Permission.managePeople.key, 'manage_people');
    expect(Permission.manageBranches.key, 'manage_branches');
    expect(Permission.manageMedicines.key, 'manage_medicines');
  });

  test('role keys match the database enum', () {
    expect(Role.branchManager.key, 'branch_manager');
    expect(Role.pharmacist.key, 'pharmacist');
    expect(Role.admin.key, 'admin');
  });

  test('every role key can be read back', () {
    for (final r in Role.values) {
      expect(roleFromKey(r.key), r);
    }
  });

  test('permission counts per role match the database matrix', () {
    expect(rolePermissions[Role.pharmacist]!.length, 9);
    expect(rolePermissions[Role.purchaser]!.length, 6);
    expect(rolePermissions[Role.branchManager]!.length, 4);
    expect(rolePermissions[Role.admin]!.length, 5);
  });

  test('the administrator configures but does not do the daily work', () {
    final admin = rolePermissions[Role.admin]!;
    expect(admin.contains(Permission.managePeople), isTrue);
    for (final p in [
      Permission.approvePlan,
      Permission.reviewPlan,
      Permission.approveTransfer,
      Permission.approveRecall,
      Permission.validateStock,
      Permission.addBatch,
    ]) {
      expect(admin.contains(p), isFalse, reason: p.name);
    }
    for (final r in [Role.pharmacist, Role.purchaser, Role.branchManager]) {
      expect(rolePermissions[r]!.contains(Permission.managePeople), isFalse);
    }
  });
}
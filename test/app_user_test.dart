import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/models/app_user.dart';
import 'package:medivo/core/models/permission_key.dart';
import 'package:medivo/core/models/role.dart';

Map<String, dynamic> _access(String role, List<String> permissions, {Map<String, dynamic>? extra}) => {
      'user_id': '00000000-0000-0000-0000-000000000001',
      'full_name': 'Rahim Uddin',
      'tenant_id': '11111111-1111-1111-1111-111111111111',
      'tenant_name': 'Dhanmondi Pharmacy Chain',
      'role': role,
      'permissions': permissions,
      ...?extra,
    };

void main() {
  test('builds the user from the my_access response', () {
    final user = AppUser.fromAccess(
      _access('branch_manager', ['approve_transfer', 'view_overview']),
      email: 'manager@medivo.test',
    );
    expect(user.role, Role.branchManager);
    expect(user.initials, 'RU');
    expect(user.can(Permission.approveTransfer), isTrue);
    expect(user.can(Permission.approvePlan), isFalse);
  });

  test('permissions come from the server, not from the role name', () {
    final user = AppUser.fromAccess(
      _access('pharmacist', ['view_overview']),
      email: 'p@medivo.test',
    );
    expect(user.can(Permission.viewOverview), isTrue);
    expect(user.can(Permission.addBatch), isFalse);
  });

  test('an unknown role is rejected', () {
    expect(
      () => AppUser.fromAccess(_access('martian', []), email: 'x@medivo.test'),
      throwsFormatException,
    );
  });

  test('the administrator role is known', () {
    final user = AppUser.fromAccess(
      _access('admin', ['manage_people']),
      email: 'a@medivo.test',
    );
    expect(user.role, Role.admin);
    expect(user.can(Permission.managePeople), isTrue);
  });

  test('roleFromKey maps database names', () {
    expect(roleFromKey('purchaser'), Role.purchaser);
    expect(roleFromKey('admin'), Role.admin);
    expect(roleFromKey('nope'), isNull);
  });

  test('a response without branch fields means access to every branch', () {
    final user = AppUser.fromAccess(_access('pharmacist', []), email: 'p@medivo.test');
    expect(user.allBranches, isTrue);
    expect(user.branches, isEmpty);
    expect(user.canSeeBranch('any-branch'), isTrue);
    expect(user.branchSummary, 'All branches');
  });

  test('a branch-limited person carries their branch list', () {
    final user = AppUser.fromAccess(
      _access('branch_manager', ['approve_transfer'], extra: {
        'all_branches': false,
        'branches': [
          {'id': 'b-1', 'name': 'Mirpur'},
          {'id': 'b-2', 'name': 'Uttara'},
        ],
      }),
      email: 'm@medivo.test',
    );
    expect(user.allBranches, isFalse);
    expect(user.branches.map((b) => b.name), ['Mirpur', 'Uttara']);
    expect(user.canSeeBranch('b-1'), isTrue);
    expect(user.canSeeBranch('b-9'), isFalse);
    expect(user.branchSummary, 'Mirpur, Uttara');
  });

  test('an empty branch list for a limited person is kept, not widened', () {
    final user = AppUser.fromAccess(
      _access('pharmacist', [], extra: {'all_branches': false, 'branches': []}),
      email: 'p@medivo.test',
    );
    expect(user.allBranches, isFalse);
    expect(user.canSeeBranch('b-1'), isFalse);
  });
}
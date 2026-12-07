import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/auth/auth_controller.dart';
import 'package:medivo/core/models/admin_access.dart';
import 'package:medivo/core/models/app_user.dart';
import 'package:medivo/core/models/role.dart';
import 'package:medivo/core/router/app_router.dart';
import 'package:medivo/features/admin/data/admin_models.dart';

AppUser _user(String role, List<String> permissions) => AppUser.fromAccess({
      'user_id': 'u1',
      'full_name': 'Test Person',
      'tenant_id': 't1',
      'tenant_name': 'Chain',
      'role': role,
      'permissions': permissions,
    }, email: 't@medivo.test');

void main() {
  group('medicine form', () {
    test('a good form is read, the code is put in capitals', () {
      final r = readMedicine(code: ' pan20 ', name: ' Pantonix 20mg ', pack: '30', price: '7.5', lead: '4');
      expect(r.error, isNull);
      expect(r.draft!.code, 'PAN20');
      expect(r.draft!.name, 'Pantonix 20mg');
      expect(r.draft!.pack, 30);
      expect(r.draft!.price, 7.5);
      expect(r.draft!.lead, 4);
    });

    test('every bad value gets a clear message', () {
      String? err(String code, String name, String pack, String price, String lead) =>
          readMedicine(code: code, name: name, pack: pack, price: price, lead: lead).error;
      expect(err('A', 'N', '1', '1', '1'), contains('product code'));
      expect(err('A B', 'N', '1', '1', '1'), contains('product code'));
      expect(err('OK1', '  ', '1', '1', '1'), contains('name'));
      expect(err('OK1', 'N', '0', '1', '1'), contains('pack size'));
      expect(err('OK1', 'N', 'x', '1', '1'), contains('pack size'));
      expect(err('OK1', 'N', '1', '-2', '1'), contains('price'));
      expect(err('OK1', 'N', '1', 'abc', '1'), contains('price'));
      expect(err('OK1', 'N', '1', '1', '400'), contains('lead time'));
      expect(err('OK1', 'N', '1', '1', '2.5'), contains('lead time'));
    });

    test('free medicine (price zero) and a zero lead time are allowed', () {
      expect(readMedicine(code: 'OK1', name: 'N', pack: '1', price: '0', lead: '0').error, isNull);
    });
  });

  group('branch and person forms', () {
    test('branch names', () {
      expect(checkBranchName('Banani'), isNull);
      expect(checkBranchName('   '), isNotNull);
      expect(checkBranchName('x' * 61), isNotNull);
    });

    test('a new person needs a valid email, a name, and branches unless all', () {
      String? check({
        bool isNew = true,
        String email = 'a@b.co',
        String name = 'Name',
        bool all = true,
        int count = 0,
      }) =>
          checkPersonForm(isNew: isNew, email: email, name: name, allBranches: all, branchCount: count);
      expect(check(), isNull);
      expect(check(email: 'nope'), contains('email'));
      expect(check(isNew: false, email: ''), isNull);
      expect(check(name: ' '), contains('name'));
      expect(check(all: false, count: 0), contains('branch'));
      expect(check(all: false, count: 2), isNull);
    });
  });

  test('a person is read from the server answer', () {
    final p = PersonRecord.fromJson({
      'user_id': 'u1',
      'email': 'rahim@x.co',
      'name': 'Rahim',
      'role': 'branch_manager',
      'active': true,
      'all_branches': false,
      'branch_ids': ['b1', 'b2'],
      'is_me': true,
    });
    expect(p.role, Role.branchManager);
    expect(p.roleLabel, 'Branch manager');
    expect(p.branchIds, ['b1', 'b2']);
    expect(p.isMe, isTrue);
    expect(PersonRecord.fromJson({
      'user_id': 'u2', 'name': 'X', 'role': 'martian', 'active': false,
    }).roleLabel, 'martian');
  });

  group('the Admin tab', () {
    test('only people with a manage permission may administer', () {
      expect(canAdminister(null), isFalse);
      expect(canAdminister(_user('pharmacist', ['view_overview', 'add_batch'])), isFalse);
      expect(canAdminister(_user('admin', ['manage_people'])), isTrue);
      expect(canAdminister(_user('admin', ['manage_medicines'])), isTrue);
    });

    test('the route is closed to everyone else', () {
      final other = AuthState(user: _user('pharmacist', ['view_overview']), stage: AuthStage.ready);
      final admin = AuthState(user: _user('admin', ['manage_people']), stage: AuthStage.ready);
      expect(redirectFor(other, '/admin'), '/home');
      expect(redirectFor(admin, '/admin'), isNull);
      expect(redirectFor(other, '/plan'), isNull);
    });
  });
}
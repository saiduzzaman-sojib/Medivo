import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/core/auth/auth_controller.dart';
import 'package:medivo/core/models/app_user.dart';
import 'package:medivo/core/router/app_router.dart';
import 'package:medivo/features/stock/data/stock_models.dart';
import 'package:medivo/features/stock/data/validate_selection.dart';

const _utt = Branch(id: 'b-utt', name: 'Uttara');
const _mir = Branch(id: 'b-mir', name: 'mirpur');
const _med = Medicine(
  id: 'm',
  productCode: 'M',
  name: 'Napa',
  packSize: 10,
  unitPrice: 2,
  leadTimeDays: 3,
);

StockItem _item(
  String id,
  Branch branch,
  int days, {
  bool validated = false,
  bool recalled = false,
}) =>
    StockItem(
      id: id,
      batchCode: id,
      quantity: 10,
      expiresOn: DateTime.now().add(Duration(days: days)),
      validated: validated,
      recalled: recalled,
      medicine: _med,
      branch: branch,
    );

AppUser _user(List<String> permissions) => AppUser.fromAccess({
      'user_id': 'u1',
      'full_name': 'Test Person',
      'tenant_id': 't1',
      'tenant_name': 'Chain',
      'role': 'pharmacist',
      'permissions': permissions,
    }, email: 't@medivo.test');

void main() {
  test('only batches that really wait for a count are listed', () {
    final list = batchesToValidate([
      _item('ok-1', _utt, 30),
      _item('done', _utt, 30, validated: true),
      _item('recalled', _utt, 30, recalled: true),
      _item('expired', _utt, -10),
      _item('ok-2', _mir, 5),
    ]);
    expect(list.map((i) => i.id), ['ok-1', 'ok-2']);
  });

  test('batches are grouped by branch name, soonest expiry first', () {
    final groups = groupByBranch([
      _item('late', _utt, 90),
      _item('m1', _mir, 20),
      _item('soon', _utt, 10),
    ]);
    expect(groups.map((g) => g.branch.name), ['mirpur', 'Uttara']);
    expect(groups[1].items.map((i) => i.id), ['soon', 'late']);
    expect(groupByBranch(const []), isEmpty);
  });

  test('a long list is split into parts', () {
    expect(chunks([1, 2, 3, 4, 5], 2), [
      [1, 2],
      [3, 4],
      [5],
    ]);
    expect(chunks(<int>[], 3), isEmpty);
    expect(chunks([1, 2], 5), [
      [1, 2],
    ]);
    expect(() => chunks([1], 0), throwsArgumentError);
  });

  test('totals add up', () {
    const a = ValidationTotals(validated: 3, skipped: 1);
    final b = a.plus(const ValidationTotals(validated: 2, skipped: 4));
    expect(b.validated, 5);
    expect(b.skipped, 5);
    expect(const ValidationTotals().validated, 0);
  });

  test('the shelf-count page is closed to people who cannot validate stock', () {
    final can = AuthState(user: _user(['validate_stock', 'view_overview']), stage: AuthStage.ready);
    final cannot = AuthState(user: _user(['view_overview']), stage: AuthStage.ready);
    expect(redirectFor(can, '/validate-stock'), isNull);
    expect(redirectFor(cannot, '/validate-stock'), '/stock');
  });
}
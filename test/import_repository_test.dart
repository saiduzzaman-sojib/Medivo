import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/features/import/data/import_mapping.dart';
import 'package:medivo/features/import/data/import_repository.dart';

void main() {
  test('a stock answer is read, and problem rows point to the row in the file', () {
    final o = ImportRepository.read(
      DataKind.stock,
      {
        'ok': true,
        'added': 2,
        'rejected': 1,
        'errors': [
          {'row': 2, 'message': 'This batch code already exists.'},
        ],
      },
      [5, 9, 12],
    );
    expect(o.ok, isTrue);
    expect(o.lines.first.count, 2);
    expect(o.lines.last.count, 1);
    expect(o.problems, ['Row 9: This batch code already exists.']);
    expect(o.message, isNull);
  });

  test('a medicine answer has four counts', () {
    final o = ImportRepository.read(
      DataKind.medicines,
      {'ok': true, 'added': 2, 'updated': 1, 'unchanged': 3, 'rejected': 0, 'errors': []},
      const [],
    );
    expect(o.lines.map((l) => l.count), [2, 1, 3, 0]);
  });

  test('a sales answer that added nothing says so', () {
    final o = ImportRepository.read(DataKind.sales, {'accepted': 0, 'rejected': 0}, const []);
    expect(o.ok, isTrue);
    expect(o.message, contains('Nothing new'));
  });

  test('a repeated file is reported when the database says so', () {
    final o = ImportRepository.read(DataKind.sales, {'accepted': 0, 'duplicate': true}, const []);
    expect(o.message, contains('before'));
  });

  test('a refusal comes back as a failure with its reason', () {
    final o = ImportRepository.read(
      DataKind.stock,
      {'ok': false, 'status': 403, 'message': 'Your role cannot add batches.'},
      const [],
    );
    expect(o.ok, isFalse);
    expect(o.message, isNotNull);
  });
}
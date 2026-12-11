import 'stock_models.dart';

/// A batch waits for a shelf count when nobody has validated it yet,
/// and it is neither recalled nor expired. The database uses the same rule.
bool needsShelfCount(StockItem i) => !i.validated && !i.recalled && i.daysLeft() > 0;

List<StockItem> batchesToValidate(List<StockItem> items) => [
      for (final i in items)
        if (needsShelfCount(i)) i,
    ];

class BranchGroup {
  const BranchGroup(this.branch, this.items);

  final Branch branch;

  /// Soonest to expire first.
  final List<StockItem> items;
}

/// Groups batches by branch (branch names in alphabetical order).
List<BranchGroup> groupByBranch(List<StockItem> items) {
  final byBranch = <String, List<StockItem>>{};
  final branches = <String, Branch>{};
  for (final i in items) {
    (byBranch[i.branch.id] ??= <StockItem>[]).add(i);
    branches[i.branch.id] = i.branch;
  }
  final ids = byBranch.keys.toList()
    ..sort((a, b) => branches[a]!.name.toLowerCase().compareTo(branches[b]!.name.toLowerCase()));
  return [
    for (final id in ids)
      BranchGroup(
        branches[id]!,
        byBranch[id]!..sort((a, b) => a.expiresOn.compareTo(b.expiresOn)),
      ),
  ];
}

/// Splits a long list into parts of at most [size].
List<List<T>> chunks<T>(List<T> list, int size) {
  if (size < 1) throw ArgumentError.value(size, 'size', 'must be at least 1');
  final out = <List<T>>[];
  for (var i = 0; i < list.length; i += size) {
    final end = i + size > list.length ? list.length : i + size;
    out.add(list.sublist(i, end));
  }
  return out;
}

class ValidationTotals {
  const ValidationTotals({this.validated = 0, this.skipped = 0});

  final int validated;
  final int skipped;

  ValidationTotals plus(ValidationTotals other) =>
      ValidationTotals(validated: validated + other.validated, skipped: skipped + other.skipped);
}
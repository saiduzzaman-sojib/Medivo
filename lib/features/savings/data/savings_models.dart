double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;
Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _l(dynamic v) => [
      for (final e in (v as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];

/// Stock value at risk, for one branch or one medicine.
class RiskRow {
  const RiskRow({required this.name, required this.atRisk, required this.expired});

  factory RiskRow.fromJson(Map<String, dynamic> j) => RiskRow(
        name: (j['name'] as String?) ?? '',
        atRisk: _d(j['at_risk']),
        expired: _d(j['expired']),
      );

  final String name;

  /// Expired plus expiring within 90 days.
  final double atRisk;
  final double expired;
}

/// What is on the shelf now, by how close it is to expiry. Money = quantity x unit price.
class SavingsExposure {
  const SavingsExposure({
    this.expired = 0,
    this.d30 = 0,
    this.d90 = 0,
    this.over90 = 0,
    this.recalled = 0,
    this.expiredBatches = 0,
    this.d30Batches = 0,
    this.d90Batches = 0,
  });

  factory SavingsExposure.fromJson(Map<String, dynamic> j) => SavingsExposure(
        expired: _d(j['expired']),
        d30: _d(j['d30']),
        d90: _d(j['d90']),
        over90: _d(j['over90']),
        recalled: _d(j['recalled']),
        expiredBatches: _i(j['expired_batches']),
        d30Batches: _i(j['d30_batches']),
        d90Batches: _i(j['d90_batches']),
      );

  final double expired;
  final double d30;
  final double d90;
  final double over90;
  final double recalled;
  final int expiredBatches;
  final int d30Batches;
  final int d90Batches;

  /// Expiring in the next 90 days (not yet expired).
  double get atRisk90 => d30 + d90;

  double get biggest => [expired, d30, d90, over90].reduce((a, b) => a > b ? a : b);
}

/// What the approved plans said they would save. An estimate, not a measurement.
class SavingsPlans {
  const SavingsPlans({
    this.total = 0,
    this.approved = 0,
    this.estimatedSaved = 0,
    this.estimatedBefore = 0,
    this.ordersValue = 0,
  });

  factory SavingsPlans.fromJson(Map<String, dynamic> j) => SavingsPlans(
        total: _i(j['total']),
        approved: _i(j['approved']),
        estimatedSaved: _d(j['estimated_saved']),
        estimatedBefore: _d(j['estimated_before']),
        ordersValue: _d(j['orders_value']),
      );

  final int total;
  final int approved;
  final double estimatedSaved;
  final double estimatedBefore;
  final double ordersValue;
}

class SavingsTransfers {
  const SavingsTransfers({this.approved = 0, this.value = 0});

  factory SavingsTransfers.fromJson(Map<String, dynamic> j) =>
      SavingsTransfers(approved: _i(j['approved']), value: _d(j['value']));

  final int approved;
  final double value;
}

/// One cycle the pharmacist recorded.
class SavedCycle {
  const SavedCycle({
    required this.label,
    required this.baseline,
    required this.plan,
    required this.createdAt,
  });

  factory SavedCycle.fromJson(Map<String, dynamic> j) => SavedCycle(
        label: (j['label'] as String?) ?? '',
        baseline: _d(j['baseline']),
        plan: _d(j['plan']),
        createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      );

  final String label;

  /// Expiry loss without the plan.
  final double baseline;

  /// Expiry loss with the plan.
  final double plan;
  final DateTime createdAt;

  double get saved => baseline - plan;
  int get savedPct => baseline <= 0 ? 0 : ((1 - plan / baseline) * 100).round();
}

/// The measured saving: the cycles that were recorded.
class SavingsOutcomes {
  const SavingsOutcomes({this.count = 0, this.baseline = 0, this.plan = 0, this.cycles = const []});

  factory SavingsOutcomes.fromJson(Map<String, dynamic> j) => SavingsOutcomes(
        count: _i(j['count']),
        baseline: _d(j['baseline']),
        plan: _d(j['plan']),
        cycles: [for (final c in _l(j['cycles'])) SavedCycle.fromJson(c)],
      );

  final int count;
  final double baseline;
  final double plan;
  final List<SavedCycle> cycles;

  double get saved => baseline - plan;
  int get savedPct => baseline <= 0 ? 0 : ((1 - plan / baseline) * 100).round();
}

class SavingsReport {
  const SavingsReport({
    required this.generatedAt,
    required this.days,
    required this.exposure,
    required this.byBranch,
    required this.byMedicine,
    required this.plans,
    required this.transfers,
    required this.outcomes,
  });

  factory SavingsReport.fromJson(Map<String, dynamic> j) => SavingsReport(
        generatedAt: DateTime.tryParse((j['generated_at'] as String?) ?? '') ?? DateTime.now(),
        days: _i(j['days']),
        exposure: SavingsExposure.fromJson(_m(j['exposure'])),
        byBranch: [for (final r in _l(j['by_branch'])) RiskRow.fromJson(r)],
        byMedicine: [for (final r in _l(j['by_medicine'])) RiskRow.fromJson(r)],
        plans: SavingsPlans.fromJson(_m(j['plans'])),
        transfers: SavingsTransfers.fromJson(_m(j['transfers'])),
        outcomes: SavingsOutcomes.fromJson(_m(j['outcomes'])),
      );

  final DateTime generatedAt;
  final int days;
  final SavingsExposure exposure;
  final List<RiskRow> byBranch;
  final List<RiskRow> byMedicine;
  final SavingsPlans plans;
  final SavingsTransfers transfers;
  final SavingsOutcomes outcomes;

  bool get hasRealized => outcomes.count > 0;

  /// "Last 365 days" or "All time" for the longest period.
  String get periodLabel => days >= 3650 ? 'All time' : 'Last $days days';
}
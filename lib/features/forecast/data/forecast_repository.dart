import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:medivo/core/network/error_text.dart';
import 'package:medivo/core/network/rpc_result.dart';
import 'forecast_models.dart';

/// Every change goes through a database function that checks the role again.
/// A failure is returned as a normal answer with the real reason, instead of
/// being thrown and hidden behind one general message.
class ForecastRepository {
  ForecastRepository(this._client);

  final SupabaseClient _client;

  Future<RpcResult> _call(String function, Map<String, dynamic> params) async {
    try {
      return RpcResult.fromRaw(await _client.rpc(function, params: params));
    } catch (e) {
      return RpcResult(ok: false, status: 500, message: describeError(e));
    }
  }

  Future<RpcResult> start({
    required String medicineId,
    required String branchId,
    required int horizon,
    required ForecastSource source,
    required String inputHash,
    String? assumption,
    Map<String, dynamic> params = const {},
  }) {
    return _call('start_forecast_run', {
      'p_medicine': medicineId,
      'p_branch': branchId,
      'p_horizon': horizon,
      'p_source': source.key,
      'p_input_hash': inputHash,
      'p_assumption': assumption,
      'p_params': params,
    });
  }

  Future<RpcResult> begin(String runId) => _call('begin_forecast_run', {'p_run': runId});

  Future<RpcResult> complete(
    String runId,
    List<ForecastPoint> points,
    ForecastMetrics metrics,
  ) {
    return _call('complete_forecast_run', {
      'p_run': runId,
      'p_points': [for (final p in points) p.toJson()],
      'p_metrics': metrics.toJson(),
    });
  }

  Future<RpcResult> fail(String runId, String code) =>
      _call('fail_forecast_run', {'p_run': runId, 'p_code': code});

  Future<List<RecentRun>> recentRuns({
    required String medicineId,
    required String branchId,
  }) async {
    final rows = await _client
        .from('forecast_runs')
        .select('id, source, horizon_days, status, model_version, attempts, assumption, metrics, created_at')
        .eq('medicine_id', medicineId)
        .eq('branch_id', branchId)
        .order('created_at', ascending: false)
        .limit(8);
    return [
      for (final r in rows) RecentRun.fromJson(Map<String, dynamic>.from(r)),
    ];
  }
}
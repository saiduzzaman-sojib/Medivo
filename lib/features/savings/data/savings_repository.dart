import 'package:supabase_flutter/supabase_flutter.dart';

import 'savings_models.dart';

/// The database refused the report, with the reason in plain words.
class SavingsRefused implements Exception {
  const SavingsRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

class SavingsRepository {
  SavingsRepository(this._client);

  final SupabaseClient _client;

  Future<SavingsReport> load(int days) async {
    final raw = await _client.rpc('savings_report', params: {'p_days': days});
    if (raw is! Map) throw const FormatException('Unexpected answer from the server.');
    final map = Map<String, dynamic>.from(raw);
    if (map['ok'] == false) {
      throw SavingsRefused((map['message'] ?? 'You cannot view this report.').toString());
    }
    return SavingsReport.fromJson(map);
  }
}
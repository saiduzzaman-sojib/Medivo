import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/error_text.dart';
import '../../../core/network/rpc_result.dart';
import '../../../core/network/supabase_providers.dart';

/// Every change goes through a database function that checks the role again.
class BulkValidateRepository {
  BulkValidateRepository(this._client);

  final SupabaseClient _client;

  Future<RpcResult> validate(List<String> ids, {String? note}) async {
    try {
      return RpcResult.fromRaw(
        await _client.rpc('validate_batches', params: {'p_batches': ids, 'p_note': note}),
      );
    } catch (e) {
      return RpcResult(ok: false, status: 500, message: describeError(e));
    }
  }
}

final bulkValidateRepositoryProvider = Provider<BulkValidateRepository>(
  (ref) => BulkValidateRepository(ref.watch(supabaseClientProvider)),
);
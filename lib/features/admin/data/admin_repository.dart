import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/error_text.dart';
import '../../../core/network/rpc_result.dart';
import '../../stock/data/stock_models.dart';
import 'admin_models.dart';

/// Every change goes through a database function that checks the role again.
/// A failure comes back as a normal answer with the real reason.
class AdminRepository {
  AdminRepository(this._client);

  final SupabaseClient _client;

  Future<RpcResult> _call(String function, Map<String, dynamic> params) async {
    try {
      return RpcResult.fromRaw(await _client.rpc(function, params: params));
    } catch (e) {
      return RpcResult(ok: false, status: 500, message: describeError(e));
    }
  }

  Future<List<PersonRecord>> people() async {
    final raw = await _client.rpc('list_people');
    return [
      for (final e in (raw as List? ?? const []))
        PersonRecord.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<List<Branch>> branches() async {
    final rows = await _client.from('branches').select().order('name');
    return [for (final r in rows) Branch.fromJson(Map<String, dynamic>.from(r))];
  }

  Future<List<Medicine>> medicines() async {
    final rows = await _client.from('medicines').select().order('name');
    return [for (final r in rows) Medicine.fromJson(Map<String, dynamic>.from(r))];
  }

  Future<RpcResult> linkPerson({
    required String email,
    required String fullName,
    required String roleKey,
    required bool allBranches,
    required List<String> branchIds,
  }) {
    return _call('link_person', {
      'p_email': email.trim(),
      'p_full_name': fullName.trim(),
      'p_role': roleKey,
      'p_all_branches': allBranches,
      'p_branch_ids': branchIds,
    });
  }

  Future<RpcResult> updatePerson({
    required String userId,
    required String fullName,
    required String roleKey,
    required bool active,
    required bool allBranches,
    required List<String> branchIds,
  }) {
    return _call('update_person', {
      'p_user': userId,
      'p_full_name': fullName.trim(),
      'p_role': roleKey,
      'p_active': active,
      'p_all_branches': allBranches,
      'p_branch_ids': branchIds,
    });
  }

  Future<RpcResult> saveBranch({required String name, String? id}) {
    return _call('save_branch', {'p_name': name.trim(), 'p_id': id});
  }

  Future<RpcResult> saveMedicine({required MedicineDraft draft, String? id}) {
    return _call('save_medicine', {
      'p_code': draft.code,
      'p_name': draft.name,
      'p_pack': draft.pack,
      'p_price': draft.price,
      'p_lead': draft.lead,
      'p_id': id,
    });
  }
}
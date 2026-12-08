import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/error_text.dart';
import '../../../core/network/rpc_result.dart';
import '../../../core/network/supabase_providers.dart';
import 'import_mapping.dart';

class OutcomeLine {
  const OutcomeLine(this.label, this.count, {this.good = true});

  final String label;
  final int count;

  /// False for refused rows, so the screen can show them in a warning colour.
  final bool good;
}

class ImportOutcome {
  const ImportOutcome({
    required this.ok,
    this.message,
    this.lines = const [],
    this.problems = const [],
  });

  final bool ok;

  /// The reason when it failed, or a note when nothing new was added.
  final String? message;
  final List<OutcomeLine> lines;

  /// Rows the database refused, in plain words with the row number of the person's file.
  final List<String> problems;
}

class ImportRepository {
  ImportRepository(this._client);

  final SupabaseClient _client;

  Future<ImportOutcome> run(DataKind kind, BuiltImport built) async {
    try {
      final dynamic raw = switch (kind) {
        DataKind.sales => await _client.rpc('import_sales_table',
            params: {'p_rows': built.rows, 'p_fingerprint': built.fingerprint}),
        DataKind.stock => await _client.rpc('import_batches', params: {'p_rows': built.rows}),
        DataKind.medicines => await _client.rpc('import_medicines', params: {'p_rows': built.rows}),
      };
      return read(kind, raw, built.sourceRows);
    } catch (e) {
      return ImportOutcome(ok: false, message: describeError(e));
    }
  }

  /// Reads the database answer. Public so it can be tested.
  static ImportOutcome read(DataKind kind, dynamic raw, List<int> sourceRows) {
    final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    if (map['ok'] == false) {
      return ImportOutcome(ok: false, message: RpcResult.fromRaw(raw).userMessage);
    }
    int n(String key) => (map[key] as num?)?.toInt() ?? 0;

    final problems = <String>[];
    for (final key in const ['errors', 'row_errors', 'rejections', 'rejected_rows']) {
      final list = map[key];
      if (list is List) {
        for (final e in list.take(30)) {
          problems.add(_problem(e, sourceRows));
        }
        break;
      }
    }

    final already = const ['duplicate', 'reused', 'already_imported', 'already', 'is_duplicate']
        .any((k) => map[k] == true);

    final lines = switch (kind) {
      DataKind.sales => [
          OutcomeLine('Rows added', n('accepted')),
          OutcomeLine('Rows refused by the database', n('rejected'), good: false),
        ],
      DataKind.stock => [
          OutcomeLine('Batches added', n('added')),
          OutcomeLine('Rows refused', n('rejected'), good: false),
        ],
      DataKind.medicines => [
          OutcomeLine('Medicines added', n('added')),
          OutcomeLine('Medicines updated', n('updated')),
          OutcomeLine('Unchanged', n('unchanged')),
          OutcomeLine('Rows refused', n('rejected'), good: false),
        ],
    };

    String? message;
    if (already) {
      message = 'This data was imported before, so nothing new was added.';
    } else if (lines.every((l) => l.count == 0)) {
      message = 'Nothing new was added. This data may have been imported before.';
    }
    return ImportOutcome(ok: true, message: message, lines: lines, problems: problems);
  }

  static String _problem(dynamic e, List<int> sourceRows) {
    if (e is Map) {
      final row = (e['row'] as num?)?.toInt();
      final text = (e['message'] ?? e['reason'] ?? e['error'] ?? 'refused').toString();
      if (row == null) return text;
      final source = (row >= 1 && row <= sourceRows.length) ? sourceRows[row - 1] : row;
      return 'Row $source: $text';
    }
    return e.toString();
  }
}

final importRepositoryProvider =
    Provider<ImportRepository>((ref) => ImportRepository(ref.watch(supabaseClientProvider)));
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/supabase_providers.dart';
import '../security/audit_controller.dart';
import '../stock/data/stock_models.dart';
import '../stock/stock_controller.dart';
import 'data/admin_models.dart';
import 'data/admin_repository.dart';

enum AdminTab {
  people('People'),
  branches('Branches'),
  medicines('Medicines');

  const AdminTab(this.label);
  final String label;
}

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepository(ref.watch(supabaseClientProvider)),
);

final adminTabProvider = StateProvider.autoDispose<AdminTab>((ref) => AdminTab.people);

final peopleProvider = FutureProvider.autoDispose<List<PersonRecord>>(
  (ref) => ref.watch(adminRepositoryProvider).people(),
);

final adminBranchesProvider = FutureProvider.autoDispose<List<Branch>>(
  (ref) => ref.watch(adminRepositoryProvider).branches(),
);

final adminMedicinesProvider = FutureProvider.autoDispose<List<Medicine>>(
  (ref) => ref.watch(adminRepositoryProvider).medicines(),
);

/// Call after any change, so every list (and the rest of the app) shows the new state.
void refreshAdmin(WidgetRef ref) {
  ref.invalidate(peopleProvider);
  ref.invalidate(adminBranchesProvider);
  ref.invalidate(adminMedicinesProvider);
  ref.invalidate(stockControllerProvider);
  ref.invalidate(auditControllerProvider);
}
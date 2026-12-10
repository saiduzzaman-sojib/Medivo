import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/supabase_providers.dart';
import 'data/savings_models.dart';
import 'data/savings_repository.dart';

final savingsRepositoryProvider = Provider<SavingsRepository>(
  (ref) => SavingsRepository(ref.watch(supabaseClientProvider)),
);

/// 30, 90, 365 days, or 3650 for "all time".
final savingsDaysProvider = StateProvider.autoDispose<int>((ref) => 365);

final savingsReportProvider = FutureProvider.autoDispose<SavingsReport>(
  (ref) => ref.watch(savingsRepositoryProvider).load(ref.watch(savingsDaysProvider)),
);
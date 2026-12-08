import '../../../core/models/app_user.dart';
import '../../../core/models/role.dart';
import 'import_mapping.dart';

extension DataKindAccess on DataKind {
  /// The permission the database checks for this kind of import.
  Permission get permission => switch (this) {
        DataKind.sales => Permission.importData,
        DataKind.stock => Permission.addBatch,
        DataKind.medicines => Permission.manageMedicines,
      };
}

/// The kinds of data this person may import.
List<DataKind> importKindsFor(AppUser? user) {
  if (user == null) return const [];
  return [for (final k in DataKind.values) if (user.can(k.permission)) k];
}

bool canImportAnything(AppUser? user) => importKindsFor(user).isNotEmpty;
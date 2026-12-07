import '../../../core/models/permission_key.dart';
import '../../../core/models/role.dart';

/// A person of the organisation, as the administrator sees them.
class PersonRecord {
  const PersonRecord({
    required this.userId,
    required this.email,
    required this.name,
    required this.roleKey,
    required this.active,
    required this.allBranches,
    required this.branchIds,
    required this.isMe,
  });

  factory PersonRecord.fromJson(Map<String, dynamic> j) => PersonRecord(
        userId: j['user_id'] as String,
        email: (j['email'] as String?) ?? '',
        name: j['name'] as String,
        roleKey: j['role'] as String,
        active: j['active'] as bool,
        allBranches: (j['all_branches'] as bool?) ?? true,
        branchIds: [for (final b in (j['branch_ids'] as List? ?? const [])) b as String],
        isMe: (j['is_me'] as bool?) ?? false,
      );

  final String userId;
  final String email;
  final String name;
  final String roleKey;
  final bool active;
  final bool allBranches;
  final List<String> branchIds;
  final bool isMe;

  Role? get role => roleFromKey(roleKey);
  String get roleLabel => role?.label ?? roleKey;
}

final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Plain-words check before anything is sent. The database checks again.
String? checkPersonForm({
  required bool isNew,
  required String email,
  required String name,
  required bool allBranches,
  required int branchCount,
}) {
  if (isNew && !_emailPattern.hasMatch(email.trim())) return 'Enter a valid email address.';
  if (name.trim().isEmpty) return 'Enter the full name.';
  if (!allBranches && branchCount == 0) return 'Choose at least one branch, or allow all branches.';
  return null;
}

String? checkBranchName(String name) {
  final t = name.trim();
  if (t.isEmpty) return 'Enter a branch name.';
  if (t.length > 60) return 'Use 60 characters or fewer.';
  return null;
}

/// A medicine, read from the form.
class MedicineDraft {
  const MedicineDraft({
    required this.code,
    required this.name,
    required this.pack,
    required this.price,
    required this.lead,
  });

  final String code;
  final String name;
  final int pack;
  final double price;
  final int lead;
}

final RegExp _codePattern = RegExp(r'^[A-Z0-9_-]{2,30}$');

/// Returns the draft, or the problem in plain words.
({MedicineDraft? draft, String? error}) readMedicine({
  required String code,
  required String name,
  required String pack,
  required String price,
  required String lead,
}) {
  final c = code.trim().toUpperCase();
  if (!_codePattern.hasMatch(c)) {
    return (draft: null, error: 'The product code needs 2 to 30 letters, digits, dashes or underscores.');
  }
  final n = name.trim();
  if (n.isEmpty || n.length > 80) {
    return (draft: null, error: 'Enter a medicine name of up to 80 characters.');
  }
  final p = int.tryParse(pack.trim());
  if (p == null || p < 1 || p > 100000) {
    return (draft: null, error: 'The pack size must be a whole number from 1 to 100000.');
  }
  final pr = double.tryParse(price.trim());
  if (pr == null || pr < 0 || pr > 1000000) {
    return (draft: null, error: 'The unit price must be between 0 and 1000000.');
  }
  final l = int.tryParse(lead.trim());
  if (l == null || l < 0 || l > 365) {
    return (draft: null, error: 'The lead time must be a whole number of days from 0 to 365.');
  }
  return (draft: MedicineDraft(code: c, name: n, pack: p, price: pr, lead: l), error: null);
}
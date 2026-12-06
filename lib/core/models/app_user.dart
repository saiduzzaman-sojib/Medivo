import 'permission_key.dart';
import 'role.dart';

/// A branch a person may work with.
class BranchRef {
  const BranchRef({required this.id, required this.name});

  final String id;
  final String name;
}

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.tenantId,
    required this.tenantName,
    required this.permissions,
    this.allBranches = true,
    this.branches = const [],
  });

  /// Builds the user from the database function `my_access()`.
  /// The server decides the role, the permissions and the branches, never the app.
  factory AppUser.fromAccess(Map<String, dynamic> m, {required String email}) {
    final role = roleFromKey(m['role'] as String);
    if (role == null) throw const FormatException('Unknown role');
    return AppUser(
      id: m['user_id'] as String,
      name: m['full_name'] as String,
      email: email,
      role: role,
      tenantId: m['tenant_id'] as String,
      tenantName: m['tenant_name'] as String,
      permissions: {for (final p in (m['permissions'] as List)) p as String},
      // An older server that does not send the field means "every branch".
      allBranches: (m['all_branches'] as bool?) ?? true,
      branches: [
        for (final b in (m['branches'] as List? ?? const []))
          BranchRef(
            id: Map<String, dynamic>.from(b as Map)['id'] as String,
            name: Map<String, dynamic>.from(b)['name'] as String,
          ),
      ],
    );
  }

  final String id;
  final String name;
  final String email;
  final Role role;

  /// Every record belongs to exactly one tenant (one pharmacy chain).
  final String tenantId;
  final String tenantName;

  /// Permission keys sent by the server, for example `approve_transfer`.
  final Set<String> permissions;

  /// True for head-office people. False when the person works with some branches only.
  final bool allBranches;

  /// The branches of a branch-limited person. Empty when [allBranches] is true.
  final List<BranchRef> branches;

  bool can(Permission permission) => permissions.contains(permission.key);

  bool canSeeBranch(String branchId) => allBranches || branches.any((b) => b.id == branchId);

  /// "All branches" or "Mirpur, Uttara".
  String get branchSummary =>
      allBranches ? 'All branches' : branches.map((b) => b.name).join(', ');

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    final first = parts.first.isEmpty ? '?' : parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }
}
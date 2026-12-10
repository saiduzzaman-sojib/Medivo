import '../../../core/models/app_user.dart';
import '../../../core/models/role.dart';

/// The report adds up every branch, so it is for people who see every branch.
/// The database checks the same rule.
bool canViewSavings(AppUser? user) =>
    user != null && user.can(Permission.viewOverview) && user.allBranches;
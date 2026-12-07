import 'app_user.dart';
import 'role.dart';

/// True when the person may open the Admin tab.
bool canAdminister(AppUser? user) {
  if (user == null) return false;
  return user.can(Permission.managePeople) ||
      user.can(Permission.manageBranches) ||
      user.can(Permission.manageMedicines);
}
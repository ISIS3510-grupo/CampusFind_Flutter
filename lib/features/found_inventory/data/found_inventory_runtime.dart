import 'found_inventory_cache.dart';

/// Process-scoped cache and the admin identity that last passed role checking.
class FoundInventoryRuntime {
  FoundInventoryRuntime._();

  static final cache = FoundInventoryCache();
  static String? _verifiedAdminUid;

  static bool isVerified(String? uid) =>
      uid != null && uid == _verifiedAdminUid;

  static void markVerified(String uid) {
    if (_verifiedAdminUid != uid) cache.clear();
    _verifiedAdminUid = uid;
  }

  static void clear() {
    _verifiedAdminUid = null;
    cache.clear();
  }

  static void onAuthUidChanged(String? uid) {
    if (uid != _verifiedAdminUid && _verifiedAdminUid != null) clear();
  }
}

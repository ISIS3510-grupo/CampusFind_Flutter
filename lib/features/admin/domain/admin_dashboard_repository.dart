import 'admin_dashboard_data.dart';

// Reads the admin dashboard (A01) and computes the Sprint 4 BQ.
abstract class AdminDashboardRepository {
  Future<AdminDashboardData> fetch();
}

// Last dashboard shown, kept on the phone for offline use.
abstract class AdminDashboardSnapshotStore {
  Future<AdminDashboardData?> read(String adminUid);
  Future<void> write(String adminUid, AdminDashboardData data);
}

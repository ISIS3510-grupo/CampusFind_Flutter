import 'office_activity.dart';

// What the admin dashboard (A01) shows.
class AdminDashboardData {
  const AdminDashboardData({
    required this.newFoundToday,
    required this.pendingClaims,
    required this.availableItems,
    required this.activity,
    required this.updatedAt,
  });

  final int newFoundToday;
  final int pendingClaims;
  final int availableItems;
  final OfficeActivity activity;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'newFoundToday': newFoundToday,
    'pendingClaims': pendingClaims,
    'availableItems': availableItems,
    'activity': activity.toJson(),
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory AdminDashboardData.fromJson(Map<String, Object?> json) {
    return AdminDashboardData(
      newFoundToday: (json['newFoundToday'] as num?)?.toInt() ?? 0,
      pendingClaims: (json['pendingClaims'] as num?)?.toInt() ?? 0,
      availableItems: (json['availableItems'] as num?)?.toInt() ?? 0,
      activity: OfficeActivity.fromJson(
        (json['activity'] as Map?)?.cast<String, Object?>() ?? const {},
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

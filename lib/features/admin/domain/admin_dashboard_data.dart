import 'office_activity.dart';

// A pending claim shown in the dashboard list (A01).
class PendingClaimSummary {
  const PendingClaimSummary({
    required this.claimId,
    required this.reportId,
    required this.foundItemId,
    required this.itemTitle,
    required this.claimantName,
    required this.createdAt,
    this.photoPath,
  });

  final String claimId;
  final String reportId;
  final String foundItemId;
  final String itemTitle;
  final String claimantName;
  final DateTime createdAt;
  final String? photoPath;

  Map<String, Object?> toJson() => {
    'claimId': claimId,
    'reportId': reportId,
    'foundItemId': foundItemId,
    'itemTitle': itemTitle,
    'claimantName': claimantName,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'photoPath': photoPath,
  };

  factory PendingClaimSummary.fromJson(Map<String, Object?> json) {
    return PendingClaimSummary(
      claimId: (json['claimId'] as String?) ?? '',
      reportId: (json['reportId'] as String?) ?? '',
      foundItemId: (json['foundItemId'] as String?) ?? '',
      itemTitle: (json['itemTitle'] as String?) ?? 'Found item',
      claimantName: (json['claimantName'] as String?) ?? 'Student',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as num?)?.toInt() ?? 0,
      ),
      photoPath: json['photoPath'] as String?,
    );
  }
}

// What the admin dashboard (A01) shows.
class AdminDashboardData {
  const AdminDashboardData({
    required this.newFoundToday,
    required this.matchesToday,
    required this.pendingClaims,
    required this.activity,
    required this.updatedAt,
    this.recentClaims = const [],
  });

  final int newFoundToday;
  final int matchesToday;
  final int pendingClaims;
  final List<PendingClaimSummary> recentClaims;
  final OfficeActivity activity;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'newFoundToday': newFoundToday,
    'matchesToday': matchesToday,
    'pendingClaims': pendingClaims,
    'recentClaims': [for (final claim in recentClaims) claim.toJson()],
    'activity': activity.toJson(),
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  factory AdminDashboardData.fromJson(Map<String, Object?> json) {
    return AdminDashboardData(
      newFoundToday: (json['newFoundToday'] as num?)?.toInt() ?? 0,
      matchesToday: (json['matchesToday'] as num?)?.toInt() ?? 0,
      pendingClaims: (json['pendingClaims'] as num?)?.toInt() ?? 0,
      recentClaims: [
        for (final claim in (json['recentClaims'] as List? ?? const []))
          PendingClaimSummary.fromJson((claim as Map).cast<String, Object?>()),
      ],
      activity: OfficeActivity.fromJson(
        (json['activity'] as Map?)?.cast<String, Object?>() ?? const {},
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

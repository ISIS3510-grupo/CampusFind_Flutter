class ClaimReviewCase {
  const ClaimReviewCase({
    required this.claimId,
    required this.reportId,
    required this.foundItemId,
    required this.claimantUid,
    required this.status,
    required this.reportTitle,
    required this.foundItemTitle,
    required this.claimantName,
    required this.claimantEmail,
    required this.ownershipAnswer,
    required this.foundPrivateDetail,
    required this.reportPrivateDetail,
  });

  final String claimId;
  final String reportId;
  final String foundItemId;
  final String claimantUid;
  final String status;
  final String reportTitle;
  final String foundItemTitle;
  final String claimantName;
  final String claimantEmail;
  final String? ownershipAnswer;
  final String? foundPrivateDetail;
  final String? reportPrivateDetail;
}

class WalkInEvidence {
  const WalkInEvidence({
    required this.reportId,
    required this.foundItemId,
    required this.reportTitle,
    required this.itemTitle,
    this.reportPrivateDetail,
    this.foundPrivateDetail,
  });
  final String reportId;
  final String foundItemId;
  final String reportTitle;
  final String itemTitle;
  final String? reportPrivateDetail;
  final String? foundPrivateDetail;
}

abstract class AdminClaimReviewRepository {
  Future<List<ClaimReviewCase>> loadClaims({
    String? reportId,
    String? foundItemId,
  });
  Future<WalkInEvidence> loadWalkInEvidence({
    required String reportId,
    required String foundItemId,
  });
  Future<bool> reviewClaim(ClaimReviewCase claim, {required bool approve});
  Future<bool> deliverClaim(ClaimReviewCase claim);
  Future<bool> deliverWalkIn({
    required String reportId,
    required String foundItemId,
    required String studentEmail,
  });
  Future<bool> closeReport({
    required String reportId,
    required String foundItemId,
  });
}

String? firestoreString(Map<String, dynamic>? data, String key) {
  final value = data?[key];
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

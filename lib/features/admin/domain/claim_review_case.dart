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

abstract class AdminClaimReviewRepository {
  Future<List<ClaimReviewCase>> loadClaims({
    String? reportId,
    String? foundItemId,
  });
  Future<bool> reviewClaim(ClaimReviewCase claim, {required bool approve});
  Future<bool> deliverClaim(ClaimReviewCase claim);
  Future<bool> closeReport({
    required String reportId,
    required String foundItemId,
  });
}

String? firestoreString(Map<String, dynamic>? data, String key) {
  final value = data?[key];
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../domain/claim_review_case.dart';

class FirestoreAdminClaimReviewRepository
    implements AdminClaimReviewRepository {
  FirestoreAdminClaimReviewRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions =
           functions ?? FirebaseFunctions.instanceFor(region: 'us-east1');

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Future<Map<String, dynamic>?> _read(String collection, String id) async =>
      (await _firestore
              .collection(collection)
              .doc(id)
              .get(const GetOptions(source: Source.server)))
          .data();

  @override
  Future<List<ClaimReviewCase>> loadClaims({
    String? reportId,
    String? foundItemId,
  }) async {
    if ((reportId == null || reportId.isEmpty) &&
        (foundItemId == null || foundItemId.isEmpty)) {
      throw ArgumentError('A report or found item is required.');
    }
    final query = reportId != null && reportId.isNotEmpty
        ? _firestore.collection('claims').where('reportId', isEqualTo: reportId)
        : _firestore
              .collection('claims')
              .where('foundItemId', isEqualTo: foundItemId);
    final snapshot = await query.get(const GetOptions(source: Source.server));
    final cases = <ClaimReviewCase>[];
    for (final claim in snapshot.docs) {
      final data = claim.data();
      if (data['status'] != 'pending' &&
          data['status'] != 'approved' &&
          data['status'] != 'delivered') {
        continue;
      }
      final currentReportId = firestoreString(data, 'reportId');
      final currentItemId = firestoreString(data, 'foundItemId');
      final claimantUid = firestoreString(data, 'claimantUid');
      if (currentReportId == null ||
          currentItemId == null ||
          claimantUid == null ||
          (foundItemId != null && currentItemId != foundItemId)) {
        continue;
      }
      final values = await Future.wait([
        _read('lostReports', currentReportId),
        _read('foundItems', currentItemId),
        _read('users', claimantUid),
        _read('claimPrivate', claim.id),
        _read('foundItemPrivate', currentItemId),
        _read('lostReportPrivate', currentReportId),
      ]);
      final report = values[0];
      final item = values[1];
      if (report == null ||
          item == null ||
          report['status'] == 'closed' ||
          (data['status'] == 'delivered'
              ? report['status'] != 'claimed' || item['status'] != 'claimed'
              : report['status'] == 'claimed' ||
                    item['status'] != 'available') ||
          report['ownerUid'] != claimantUid) {
        continue;
      }
      cases.add(
        ClaimReviewCase(
          claimId: claim.id,
          reportId: currentReportId,
          foundItemId: currentItemId,
          claimantUid: claimantUid,
          status: data['status'] as String,
          reportTitle: firestoreString(report, 'title') ?? 'Lost report',
          foundItemTitle: firestoreString(item, 'title') ?? 'Found item',
          claimantName:
              firestoreString(values[2], 'displayName') ??
              firestoreString(values[2], 'name') ??
              'Student',
          claimantEmail:
              firestoreString(values[2], 'email') ?? 'Email unavailable',
          ownershipAnswer: firestoreString(values[3], 'ownershipAnswer'),
          foundPrivateDetail: firestoreString(
            values[4],
            'privateCharacteristics',
          ),
          reportPrivateDetail: firestoreString(
            values[5],
            'privateVerificationDetail',
          ),
        ),
      );
    }
    return cases;
  }

  Future<bool> _call(
    String name,
    Map<String, dynamic> data, {
    required String expectedStatus,
  }) async {
    final response = await _functions
        .httpsCallable(name)
        .call<Map<Object?, Object?>>(data);
    return response.data['changed'] == true ||
        response.data['status'] == expectedStatus;
  }

  @override
  Future<bool> reviewClaim(ClaimReviewCase claim, {required bool approve}) =>
      _call('adminReviewClaim', {
        'claimId': claim.claimId,
        'reportId': claim.reportId,
        'foundItemId': claim.foundItemId,
        'decision': approve ? 'approved' : 'rejected',
        'ownershipVerified': approve,
      }, expectedStatus: approve ? 'approved' : 'rejected');

  @override
  Future<bool> deliverClaim(ClaimReviewCase claim) =>
      _call('adminDeliverClaim', {
        'claimId': claim.claimId,
        'reportId': claim.reportId,
        'foundItemId': claim.foundItemId,
        'ownershipVerified': true,
        'physicalIdVerified': true,
      }, expectedStatus: 'delivered');

  @override
  Future<bool> closeReport({
    required String reportId,
    required String foundItemId,
  }) => _call('adminCloseReport', {
    'reportId': reportId,
    'foundItemId': foundItemId,
  }, expectedStatus: 'closed');
}

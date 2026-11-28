import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/pending_claim_reference.dart';

class PendingClaimRepository {
  const PendingClaimRepository({this.firestore});

  final FirebaseFirestore? firestore;

  Future<List<PendingClaimReference>> getPendingClaims() async {
    final snapshot = await (firestore ?? FirebaseFirestore.instance)
        .collection('claims')
        .where('status', isEqualTo: 'pending')
        .get(const GetOptions(source: Source.server));
    return [
      for (final doc in snapshot.docs)
        if (doc.data()['reportId'] case final String reportId)
          if (doc.data()['foundItemId'] case final String itemId)
            if (reportId.isNotEmpty && itemId.isNotEmpty)
              PendingClaimReference(
                id: doc.id,
                reportId: reportId,
                foundItemId: itemId,
              ),
    ];
  }
}

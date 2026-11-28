import 'package:cloud_functions/cloud_functions.dart';

import '../domain/walk_in_delivery_repository.dart';

class FirestoreWalkInDeliveryRepository implements WalkInDeliveryRepository {
  FirestoreWalkInDeliveryRepository({FirebaseFunctions? functions})
    : _functions =
          functions ?? FirebaseFunctions.instanceFor(region: 'us-east1');

  final FirebaseFunctions _functions;

  @override
  Future<void> deliver({
    required String foundItemId,
    required String studentEmail,
  }) async {
    await _functions.httpsCallable('adminDeliverWalkIn').call({
      'foundItemId': foundItemId,
      'studentEmail': studentEmail,
      'physicalIdVerified': true,
      'ownershipVerified': true,
    });
  }
}

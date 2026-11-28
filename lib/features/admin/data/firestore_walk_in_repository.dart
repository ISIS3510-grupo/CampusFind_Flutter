import 'package:cloud_functions/cloud_functions.dart';

abstract class WalkInDeliveryRepository {
  Future<void> deliver({
    required String foundItemId,
    required String studentEmail,
  });
}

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

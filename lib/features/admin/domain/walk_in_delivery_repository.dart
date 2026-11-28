// Registers a walk-in delivery (A09): a student who comes to the office
// without a claim in the app.
abstract class WalkInDeliveryRepository {
  Future<void> deliver({
    required String foundItemId,
    required String studentEmail,
  });
}

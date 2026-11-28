import 'found_item_draft.dart';

enum RegistrationResult { sent, queued }

// Registers found items from the office (A02). Writes to Firestore when there
// is a connection and keeps the item in the SQLite outbox when there is not
// (or when Firestore does not answer in time). Pending items are sent again
// when the connection comes back.
abstract class FoundItemRegistrationRepository {
  String newId();
  Future<RegistrationResult> register(FoundItemDraft draft);
  Future<int> syncPending();
  Future<int> pendingCount();
}

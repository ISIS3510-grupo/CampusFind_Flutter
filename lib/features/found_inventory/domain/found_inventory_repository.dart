import 'found_inventory_item.dart';

abstract class FoundInventoryRepository {
  Future<FoundInventoryItem?> getById(String id, {bool refresh = false});
  Future<List<FoundInventoryItem>> listItems();
  Future<String?> getPrivateOwnershipDetail(String id);
  FoundInventoryItem? getCached(String id);
  void invalidate(String id);
  void clear();
}

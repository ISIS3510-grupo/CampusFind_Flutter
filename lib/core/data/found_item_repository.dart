import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/found_item.dart';

class FoundItemRepository {
  const FoundItemRepository({this.firestore});

  final FirebaseFirestore? firestore;

  Future<FoundItem?> getById(String foundItemId) async {
    if (foundItemId.trim().isEmpty) return null;
    final snapshot = await (firestore ?? FirebaseFirestore.instance)
        .collection('foundItems')
        .doc(foundItemId)
        .get(const GetOptions(source: Source.server));
    final data = snapshot.data();
    return data == null ? null : FoundItem.fromFirestore(foundItemId, data);
  }

  Future<List<FoundItem>> getAvailableItems() async {
    final snapshot = await (firestore ?? FirebaseFirestore.instance)
        .collection('foundItems')
        .where('status', isEqualTo: 'available')
        .get();
    final items = <FoundItem>[];
    for (final doc in snapshot.docs) {
      try {
        items.add(FoundItem.fromFirestore(doc.id, doc.data()));
      } catch (error) {
        // Skip malformed documents so valid items are always displayed.
        debugPrint('Skipped found item ${doc.id}: ${error.runtimeType}');
      }
    }
    return items;
  }

  Future<List<FoundItem>> getAllFoundItems() async {
    final snapshot = await (firestore ?? FirebaseFirestore.instance)
        .collection('foundItems')
        .get();
    final items = <FoundItem>[];
    for (final doc in snapshot.docs) {
      try {
        items.add(FoundItem.fromFirestore(doc.id, doc.data()));
      } catch (error) {
        debugPrint('Skipped found item ${doc.id}: ${error.runtimeType}');
      }
    }
    return items;
  }
}

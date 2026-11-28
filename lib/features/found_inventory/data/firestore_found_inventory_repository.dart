import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../domain/found_inventory_item.dart';
import '../domain/found_inventory_repository.dart';
import 'found_inventory_cache.dart';
import 'found_inventory_runtime.dart';

class FirestoreFoundInventoryRepository implements FoundInventoryRepository {
  FirestoreFoundInventoryRepository({
    FirebaseFirestore? firestore,
    FoundInventoryCache? cache,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _cache = cache ?? FoundInventoryRuntime.cache;

  final FirebaseFirestore _firestore;
  final FoundInventoryCache _cache;

  @override
  Future<FoundInventoryItem?> getById(String id, {bool refresh = false}) async {
    if (id.trim().isEmpty) return null;
    // A refresh skips the cache but keeps the entry until the server answers,
    // so the offline fallback still has it if the read fails.
    if (!refresh) {
      final cached = _cache.get(id);
      if (cached != null) return cached;
    }
    final epoch = _cache.epoch;

    final watch = Stopwatch()..start();
    final timeline = developer.TimelineTask()
      ..start('A05 Firestore item request');
    try {
      final snapshot = await _firestore
          .collection('foundItems')
          .doc(id)
          .get(const GetOptions(source: Source.server));
      final data = snapshot.data();
      if (data == null) {
        if (refresh) invalidate(id);
        return null;
      }
      final item = FoundInventoryItem.fromFirestore(id, data);
      // Do not cache data read with a session that has since been cleared.
      if (_cache.epoch == epoch) _cache.put(item);
      return item;
    } finally {
      timeline.finish();
      debugPrint('Firestore request duration: ${watch.elapsedMilliseconds}ms');
    }
  }

  @override
  Future<List<FoundInventoryItem>> listItems() async {
    final watch = Stopwatch()..start();
    try {
      final snapshot = await _firestore
          .collection('foundItems')
          .orderBy('createdAt', descending: true)
          .limit(50)
          .get(const GetOptions(source: Source.server));
      return snapshot.docs
          .map((doc) => FoundInventoryItem.fromFirestore(doc.id, doc.data()))
          .toList();
    } finally {
      debugPrint('Firestore request duration: ${watch.elapsedMilliseconds}ms');
    }
  }

  @override
  Future<String?> getPrivateOwnershipDetail(String id) async {
    final watch = Stopwatch()..start();
    try {
      // Separate staff-only document. Never stored in FoundInventoryCache.
      final snapshot = await _firestore
          .collection('foundItemPrivate')
          .doc(id)
          .get(const GetOptions(source: Source.server));
      return snapshot.data()?['privateCharacteristics'] as String?;
    } finally {
      debugPrint('Firestore request duration: ${watch.elapsedMilliseconds}ms');
    }
  }

  @override
  FoundInventoryItem? getCached(String id) => _cache.get(id);

  @override
  void invalidate(String id) => _cache.invalidate(id);

  @override
  void clear() => _cache.clear();
}

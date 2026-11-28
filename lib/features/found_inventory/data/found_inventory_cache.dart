import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../domain/found_inventory_item.dart';

class FoundInventoryCache {
  FoundInventoryCache({
    this.capacity = 10,
    this.ttl = const Duration(minutes: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    assert(capacity > 0);
  }

  final int capacity;
  final Duration ttl;
  final DateTime Function() _now;
  final LinkedHashMap<String, _Entry> _entries = LinkedHashMap();

  // Changes on every clear() (sign-out or another admin). A request that
  // started before a clear must not store its result afterwards.
  int _epoch = 0;
  int get epoch => _epoch;

  int get length {
    _removeExpired();
    return _entries.length;
  }

  FoundInventoryItem? get(String id) {
    final watch = Stopwatch()..start();
    return developer.Timeline.timeSync('A05 cache retrieval', () {
      final entry = _entries.remove(id);
      if (entry == null) {
        _removeExpired();
        debugPrint(
          'CACHE MISS; cache retrieval duration: ${watch.elapsedMicroseconds}us',
        );
        return null;
      }
      if (!_now().isBefore(entry.expiresAt)) {
        _removeExpired();
        debugPrint(
          'CACHE EXPIRED; cache retrieval duration: ${watch.elapsedMicroseconds}us',
        );
        return null;
      }
      // Removing then inserting moves this key to the most recently used end.
      _removeExpired();
      _entries[id] = entry;
      debugPrint(
        'CACHE HIT; cache retrieval duration: ${watch.elapsedMicroseconds}us',
      );
      return entry.item;
    });
  }

  void put(FoundInventoryItem item) {
    _removeExpired();
    _entries.remove(item.id);
    _entries[item.id] = _Entry(item, _now().add(ttl));
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
      debugPrint('LRU EVICTION');
    }
  }

  void invalidate(String id) {
    _entries.remove(id);
    debugPrint('CACHE INVALIDATION');
  }

  void clear() {
    _epoch++;
    _entries.clear();
    debugPrint('CACHE INVALIDATION');
  }

  void _removeExpired() {
    final expired = _entries.entries
        .where((entry) => !_now().isBefore(entry.value.expiresAt))
        .map((entry) => entry.key)
        .toList();
    for (final id in expired) {
      _entries.remove(id);
      debugPrint('CACHE EXPIRED');
    }
  }
}

class _Entry {
  const _Entry(this.item, this.expiresAt);

  final FoundInventoryItem item;
  final DateTime expiresAt;
}

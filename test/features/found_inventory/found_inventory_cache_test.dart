import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_cache.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_runtime.dart';
import 'package:campusfind_flutter/features/found_inventory/domain/found_inventory_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FoundInventoryItem item(String id) => FoundInventoryItem(
    id: id,
    title: id,
    status: 'available',
    locationName: 'Campus',
    foundAt: DateTime(2026, 9, 11),
  );

  test('cache hit updates LRU order and capacity evicts oldest', () {
    final cache = FoundInventoryCache();
    for (var i = 0; i < 10; i++) {
      cache.put(item('$i'));
    }
    expect(cache.get('0'), isNotNull); // 0 becomes most recently used.
    cache.put(item('10'));

    expect(cache.length, 10);
    expect(cache.get('1'), isNull);
    expect(cache.get('0'), isNotNull);
    expect(cache.get('10'), isNotNull);
  });

  test('entry expires after five minutes and is removed', () {
    var now = DateTime(2026, 9, 11);
    final cache = FoundInventoryCache(now: () => now);
    cache.put(item('one'));
    now = now.add(const Duration(minutes: 4, seconds: 59));
    expect(cache.get('one'), isNotNull);
    now = now.add(const Duration(seconds: 1));
    expect(cache.get('one'), isNull);
    expect(cache.length, 0);
  });

  test('lookup also removes other expired entries', () {
    var now = DateTime(2026, 9, 11);
    final cache = FoundInventoryCache(now: () => now);
    cache.put(item('old'));
    now = now.add(const Duration(minutes: 4));
    cache.put(item('new'));
    now = now.add(const Duration(minutes: 1));
    expect(cache.get('new'), isNotNull);
    expect(cache.length, 1);
  });

  test('invalidate and clear remove entries', () {
    final cache = FoundInventoryCache();
    cache.put(item('one'));
    cache.put(item('two'));
    cache.invalidate('one');
    expect(cache.get('one'), isNull);
    cache.clear();
    expect(cache.get('two'), isNull);
  });

  test('administrator account change clears the shared memory cache', () {
    FoundInventoryRuntime.markVerified('admin-1');
    FoundInventoryRuntime.cache.put(item('one'));
    FoundInventoryRuntime.onAuthUidChanged('admin-2');
    expect(FoundInventoryRuntime.cache.get('one'), isNull);
    expect(FoundInventoryRuntime.isVerified('admin-1'), isFalse);
  });
}

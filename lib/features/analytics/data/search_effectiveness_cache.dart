import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/search_effectiveness_summary.dart';

/// Caching tactic implementation for the Search Effectiveness BQ analytics.
/// Provides cache-first instant loading, TTL-based expiration, and offline resilience.
class SearchEffectivenessCache {
  const SearchEffectivenessCache({
    this.prefs,
    this.defaultTtl = const Duration(minutes: 10),
  });

  final SharedPreferences? prefs;
  final Duration defaultTtl;

  static const String _dataKey = 'search_effectiveness_cache_summary_v1';
  static const String _timestampKey = 'search_effectiveness_cache_time_v1';

  Future<SharedPreferences> _getPrefs() async {
    if (prefs != null) return prefs!;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      SharedPreferences.setMockInitialValues({});
    }
    return SharedPreferences.getInstance();
  }

  /// Retrieves the cached summary if available in local storage.
  Future<SearchEffectivenessSummary?> get() async {
    try {
      final p = await _getPrefs();
      final raw = p.getString(_dataKey);
      if (raw == null) return null;

      final map = jsonDecode(raw) as Map<String, dynamic>;
      return SearchEffectivenessSummary.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  /// Saves the summary and updates the cache timestamp.
  Future<void> put(
    SearchEffectivenessSummary summary, {
    DateTime? now,
  }) async {
    try {
      final p = await _getPrefs();
      final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
      final raw = jsonEncode(summary.toMap());
      await p.setString(_dataKey, raw);
      await p.setInt(_timestampKey, timestamp);
    } catch (_) {}
  }

  /// Checks whether the cached data has exceeded its Time-To-Live (TTL).
  Future<bool> isExpired({Duration? ttl, DateTime? now}) async {
    try {
      final p = await _getPrefs();
      final timestamp = p.getInt(_timestampKey);
      if (timestamp == null) return true;

      final cacheTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
      final currentTime = now ?? DateTime.now();
      final effectiveTtl = ttl ?? defaultTtl;

      return currentTime.difference(cacheTime) > effectiveTtl;
    } catch (_) {
      return true;
    }
  }

  /// Clears the cached summary and timestamp.
  Future<void> clear() async {
    try {
      final p = await _getPrefs();
      await p.remove(_dataKey);
      await p.remove(_timestampKey);
    } catch (_) {}
  }
}

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/admin_record_item.dart';

/// Local storage service for admin search records.
/// Provides offline availability and instantaneous cache-first loading.
class AdminRecordsLocalStorage {
  const AdminRecordsLocalStorage({this.prefs});

  final SharedPreferences? prefs;

  // v1 contained report cards inferred from status without a pending claim.
  static const String _storageKey = 'admin_records_cache_v2';

  Future<SharedPreferences> _getPrefs() async =>
      prefs ?? await SharedPreferences.getInstance();

  /// Loads cached admin records from local SharedPreferences storage.
  Future<List<AdminRecordItem>> loadRecords() async {
    try {
      final prefs = await _getPrefs();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return const [];

      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => AdminRecordItem.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Persists the latest records in local SharedPreferences storage.
  Future<void> saveRecords(List<AdminRecordItem> records) async {
    try {
      final prefs = await _getPrefs();
      final raw = jsonEncode(records.map((r) => r.toJson()).toList());
      await prefs.setString(_storageKey, raw);
    } catch (_) {}
  }

  /// Clears the local storage cache.
  Future<void> clear() async {
    try {
      final prefs = await _getPrefs();
      await prefs.remove(_storageKey);
    } catch (_) {}
  }
}

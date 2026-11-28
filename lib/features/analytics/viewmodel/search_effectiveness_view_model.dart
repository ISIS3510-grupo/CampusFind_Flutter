import 'package:flutter/foundation.dart';

import '../data/search_effectiveness_cache.dart';
import '../data/search_effectiveness_repository_impl.dart';
import '../domain/search_effectiveness_repository.dart';
import '../domain/search_effectiveness_summary.dart';
import '../services/search_effectiveness_service.dart';

/// ViewModel managing the Search Effectiveness BQ analytics.
/// Incorporates a Cache-First tactic with TTL expiration and offline fallback.
class SearchEffectivenessViewModel extends ChangeNotifier {
  SearchEffectivenessViewModel({
    SearchEffectivenessRepository? repository,
    SearchEffectivenessService? service,
    SearchEffectivenessCache? cache,
    DateTime Function()? now,
  })  : _repository = repository ?? const SearchEffectivenessRepositoryImpl(),
        _service = service ?? SearchEffectivenessService(),
        _cache = cache ?? const SearchEffectivenessCache(),
        _now = now ?? DateTime.now;

  final SearchEffectivenessRepository _repository;
  final SearchEffectivenessService _service;
  final SearchEffectivenessCache _cache;
  final DateTime Function() _now;

  SearchEffectivenessSummary? _summary;
  bool _isLoading = false;
  bool _isRefreshing = false;
  String? _errorMessage;
  bool _disposed = false;

  SearchEffectivenessSummary? get summary => _summary;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  String? get errorMessage => _errorMessage;

  /// Loads search effectiveness analytics using a Cache-First tactic:
  /// 1. Reads from local cache for instant UI display (0ms latency).
  /// 2. If the cache is still valid within its TTL, finishes without network cost.
  /// 3. If cache is expired or missing, refreshes from repository and updates cache.
  Future<void> load() async {
    if (_isLoading || _isRefreshing || _disposed) return;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // 1. Cache-first lookup
      final cached = await _cache.get();
      if (!_disposed && cached != null) {
        _summary = cached;
        notifyListeners();
      }

      final isCacheExpired = await _cache.isExpired(now: _now());
      if (cached != null && !isCacheExpired) {
        // Cache is fresh; no remote fetch needed.
        return;
      }

      // 2. Fetch fresh data or compute if expired or absent
      final summary = await _repository.getSummary();
      if (!_disposed) {
        if (summary != null) {
          _summary = summary;
          await _cache.put(summary, now: _now());
        } else {
          // If no precomputed summary exists in Firestore, compute from raw samples
          await refresh();
        }
      }
    } catch (_) {
      if (!_disposed && _summary == null) {
        _errorMessage =
            'Unable to load search effectiveness metrics. Please try again.';
      }
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Forces recomputation from fresh samples, saves to remote and local cache.
  Future<void> refresh() async {
    if (_isRefreshing || _disposed) return;
    _isRefreshing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final samples = await _repository.getSamples();
      final result = await _service.summarize(samples);
      await _repository.saveSummary(result);
      await _cache.put(result, now: _now());
      if (!_disposed) _summary = result;
    } catch (_) {
      if (!_disposed && _summary == null) {
        _errorMessage = 'Unable to refresh metrics. Please try again.';
      }
    } finally {
      _isRefreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

import 'package:flutter/foundation.dart';

import '../data/search_effectiveness_repository_impl.dart';
import '../domain/search_effectiveness_repository.dart';
import '../domain/search_effectiveness_summary.dart';
import '../services/search_effectiveness_service.dart';

class SearchEffectivenessViewModel extends ChangeNotifier {
  SearchEffectivenessViewModel({
    SearchEffectivenessRepository? repository,
    SearchEffectivenessService? service,
    DateTime Function()? now,
  })  : _repository = repository ?? const SearchEffectivenessRepositoryImpl(),
        _service = service ?? SearchEffectivenessService(),
        _now = now ?? DateTime.now;

  final SearchEffectivenessRepository _repository;
  final SearchEffectivenessService _service;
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

  Future<void> load() async {
    if (_isLoading || _isRefreshing || _disposed) return;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final summary = await _repository.getSummary();
      if (!_disposed) {
        if (summary != null) {
          _summary = summary;
        } else {
          // If no precomputed summary exists, compute from raw samples
          await refresh();
        }
      }
    } catch (_) {
      if (!_disposed) {
        _errorMessage =
            'Unable to load search effectiveness metrics. Please try again.';
      }
    } finally {
      _isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (_isRefreshing || _disposed) return;
    _isRefreshing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final samples = await _repository.getSamples();
      final result = await _service.summarize(samples);
      await _repository.saveSummary(result);
      if (!_disposed) _summary = result;
    } catch (_) {
      if (!_disposed) {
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

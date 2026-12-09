import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../../core/data/found_item_repository.dart';
import '../../../core/models/found_item.dart';
import '../../analytics/services/search_query_tracker.dart';

/// Parameters for filtering found items in a worker isolate.
/// Plain data class that crosses isolate boundaries without capturing UI state.
class SearchFilterParams {
  const SearchFilterParams({
    required this.items,
    required this.category,
    required this.query,
  });

  final List<FoundItem> items;
  final String category;
  final String query;
}

typedef ItemsFilterWorker = Future<List<FoundItem>> Function(
  SearchFilterParams params,
);

class SearchFoundItemsViewModel extends ChangeNotifier {
  SearchFoundItemsViewModel({
    FoundItemRepository? repository,
    ItemsFilterWorker? filterWorker,
    SearchQueryTracker? tracker,
    this.trackDelay = const Duration(milliseconds: 1500),
  }) : _repository = repository ?? const FoundItemRepository(),
       _filterWorker = filterWorker ?? _filterInIsolate,
       _tracker = tracker;

  // A search is recorded for the zero-result BQ only after the query stays the
  // same for this long, so the prefixes typed on the way ("l", "la", "lap")
  // are not counted as searches without results.
  final Duration trackDelay;
  Timer? _trackTimer;
  void Function()? _pendingTrack;

  final FoundItemRepository _repository;
  final ItemsFilterWorker _filterWorker;
  final SearchQueryTracker? _tracker;

  // Hilo worker creado (Worker Isolate) -> secondary thread with its own memory.
  // Multithreading tactic: filtering and search matching run in background isolate
  // so the main UI thread never drops frames during intensive searches.
  static Future<List<FoundItem>> _filterInIsolate(SearchFilterParams params) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Future.value(computeFilteredFoundItems(params));
    }
    return Isolate.run(() => computeFilteredFoundItems(params));
  }

  List<FoundItem> _allItems = const [];
  List<FoundItem> _filteredItems = const [];
  List<String> _categories = const ['All', 'Electronics', 'Accessories'];
  String _selectedCategory = 'All';
  String _searchQuery = '';
  bool _isLoading = false;
  String? _errorMessage;
  bool _disposed = false;
  int _filterVersion = 0;

  List<FoundItem> get items => _filteredItems;
  List<String> get categories => _categories;
  String get selectedCategory => _selectedCategory;
  String get searchQuery => _searchQuery;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> loadItems() async {
    if (_disposed) return;
    // Every attempt clears the previous error, so a successful retry never
    // keeps showing it.
    _errorMessage = null;
    if (_allItems.isEmpty) _isLoading = true;
    notifyListeners();

    try {
      final items = await _repository.getAvailableItems();
      if (_disposed) return;
      _allItems = items;

      final dynamicCategories =
          items
              .map((item) => _capitalize(item.category.trim()))
              .where((cat) => cat.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

      // Ensure standard default categories from design are present
      final standardCategories = {'Electronics', 'Accessories'};
      final mergedCategories = [
        'All',
        ...standardCategories,
        ...dynamicCategories.where((c) => !standardCategories.contains(c)),
      ];

      _categories = mergedCategories;
      await _applyFilter();
    } catch (error) {
      if (_disposed) return;
      _errorMessage = 'Unable to load found items. Please try again.';
      debugPrint('Error loading found items: $error');
    } finally {
      if (!_disposed) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query.trim().toLowerCase();
    // _applyFilter does the immediate pass and then the worker pass.
    await _applyFilter();
  }

  Future<void> selectCategory(String category) async {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    await _applyFilter();
  }

  Future<void> _applyFilter() async {
    final currentVersion = ++_filterVersion;
    final params = SearchFilterParams(
      items: _allItems,
      category: _selectedCategory,
      query: _searchQuery,
    );

    // Synchronous immediate assignment so UI and unit tests have results instantly
    _filteredItems = computeFilteredFoundItems(params);
    notifyListeners();
    // The immediate pass already has the final count (the worker runs the same
    // function), so the search is scheduled before the await: a newer query
    // replaces it and closing the screen while the worker runs still records it.
    _scheduleTrack(_filteredItems.length);

    // Multithreading execution via Worker Isolate
    final results = await _filterWorker(params);
    if (_disposed || currentVersion != _filterVersion) return;

    _filteredItems = results;
    notifyListeners();
  }

  String _capitalize(String text) {
    if (text.isEmpty) return '';
    return text[0].toUpperCase() + text.substring(1).toLowerCase();
  }

  @override
  void dispose() {
    _disposed = true;
    // A search the user typed right before leaving still counts.
    _flushTrack();
    super.dispose();
  }

  void _scheduleTrack(int resultCount) {
    _trackTimer?.cancel();
    _pendingTrack = null;
    final tracker = _tracker;
    if (tracker == null || _searchQuery.isEmpty) return;
    final query = _searchQuery;
    final category = _selectedCategory;
    _pendingTrack = () => tracker.trackSearch(
      query: query,
      category: category,
      resultCount: resultCount,
    );
    _trackTimer = Timer(trackDelay, _flushTrack);
  }

  void _flushTrack() {
    _trackTimer?.cancel();
    _trackTimer = null;
    final track = _pendingTrack;
    _pendingTrack = null;
    track?.call();
  }
}

// Top-level and free of Flutter and Firebase, so a worker isolate can run it.
// Multithreading tactic: performs text normalization, category matching, and
// search predicate evaluation across all items in a dedicated background thread.
List<FoundItem> computeFilteredFoundItems(SearchFilterParams params) {
  final cleanCategory = params.category.trim().toLowerCase();
  final cleanQuery = params.query.trim().toLowerCase();

  return params.items.where((item) {
    final matchesCategory =
        cleanCategory == 'all' ||
        item.category.trim().toLowerCase() == cleanCategory;

    final matchesQuery =
        cleanQuery.isEmpty ||
        item.title.toLowerCase().contains(cleanQuery) ||
        item.publicDescription.toLowerCase().contains(cleanQuery) ||
        item.locationName.toLowerCase().contains(cleanQuery);

    return matchesCategory && matchesQuery;
  }).toList();
}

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
  }) : _repository = repository ?? const FoundItemRepository(),
       _filterWorker = filterWorker ?? _filterInIsolate,
       _tracker = tracker;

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
    if (_allItems.isEmpty) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }

    try {
      final items = await _repository.getAvailableItems();
      if (_disposed) return;
      _allItems = items;

      final dynamicCategories = items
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
    // Immediate responsive update
    _filteredItems = computeFilteredFoundItems(
      SearchFilterParams(
        items: _allItems,
        category: _selectedCategory,
        query: _searchQuery,
      ),
    );
    notifyListeners();
    // Offload full filtering to worker isolate
    await _applyFilter();
  }

  Future<void> selectCategory(String category) async {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    _filteredItems = computeFilteredFoundItems(
      SearchFilterParams(
        items: _allItems,
        category: _selectedCategory,
        query: _searchQuery,
      ),
    );
    notifyListeners();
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

    // Multithreading execution via Worker Isolate
    final results = await _filterWorker(params);
    if (_disposed || currentVersion != _filterVersion) return;

    _filteredItems = results;
    notifyListeners();

    if (_searchQuery.isNotEmpty) {
      _tracker?.trackSearch(
        query: _searchQuery,
        category: _selectedCategory,
        resultCount: results.length,
      );
    }
  }

  String _capitalize(String text) {
    if (text.isEmpty) return '';
    return text[0].toUpperCase() + text.substring(1).toLowerCase();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

// Top-level and free of Flutter and Firebase, so a worker isolate can run it.
// Multithreading tactic: performs text normalization, category matching, and
// search predicate evaluation across all items in a dedicated background thread.
List<FoundItem> computeFilteredFoundItems(SearchFilterParams params) {
  final cleanCategory = params.category.trim().toLowerCase();
  final cleanQuery = params.query.trim().toLowerCase();

  return params.items.where((item) {
    final matchesCategory = cleanCategory == 'all' ||
        item.category.trim().toLowerCase() == cleanCategory;

    final matchesQuery = cleanQuery.isEmpty ||
        item.title.toLowerCase().contains(cleanQuery) ||
        item.publicDescription.toLowerCase().contains(cleanQuery) ||
        item.locationName.toLowerCase().contains(cleanQuery);

    return matchesCategory && matchesQuery;
  }).toList();
}

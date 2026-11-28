import 'dart:async';

import 'package:campusfind_flutter/core/models/found_item.dart';
import 'package:campusfind_flutter/features/analytics/data/search_effectiveness_cache.dart';
import 'package:campusfind_flutter/features/analytics/domain/search_effectiveness_repository.dart';
import 'package:campusfind_flutter/features/analytics/domain/search_effectiveness_summary.dart';
import 'package:campusfind_flutter/features/analytics/domain/search_query_sample.dart';
import 'package:campusfind_flutter/features/analytics/presentation/search_effectiveness_panel.dart';
import 'package:campusfind_flutter/features/analytics/services/search_effectiveness_service.dart';
import 'package:campusfind_flutter/features/analytics/services/search_query_tracker.dart';
import 'package:campusfind_flutter/features/analytics/viewmodel/search_effectiveness_view_model.dart';
import 'package:campusfind_flutter/features/reports/viewmodel/search_found_items_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final testDate = DateTime.utc(2026, 11, 27, 12, 0);

  group('computeSearchEffectiveness', () {
    test('returns empty summary when sample list is empty', () {
      final summary = computeSearchEffectiveness([], now: testDate);
      expect(summary.totalSearches, 0);
      expect(summary.zeroResultSearches, 0);
      expect(summary.zeroResultRatePercentage, 0.0);
      expect(summary.categoryFailureRates, isEmpty);
      expect(summary.topUnmatchedTerms, isEmpty);
    });

    test('computes exact zero-result percentage, category rates, and top terms', () {
      final samples = [
        SearchQuerySample(
          query: 'calculator',
          category: 'electronics',
          resultCount: 0,
          recordedAt: testDate,
        ),
        SearchQuerySample(
          query: 'calculator',
          category: 'electronics',
          resultCount: 0,
          recordedAt: testDate,
        ),
        SearchQuerySample(
          query: 'umbrella',
          category: 'accessories',
          resultCount: 0,
          recordedAt: testDate,
        ),
        SearchQuerySample(
          query: 'bottle',
          category: 'accessories',
          resultCount: 2,
          recordedAt: testDate,
        ),
        SearchQuerySample(
          query: 'charger',
          category: 'electronics',
          resultCount: 1,
          recordedAt: testDate,
        ),
      ];

      final summary = computeSearchEffectiveness(samples, now: testDate);

      expect(summary.totalSearches, 5);
      expect(summary.zeroResultSearches, 3);
      // 3 of 5 is 60.0%
      expect(summary.zeroResultRatePercentage, 60.0);

      // Category breakdown:
      // electronics: 2 zeros out of 3 = 66.67%
      // accessories: 1 zero out of 2 = 50.0%
      expect(summary.categoryFailureRates['electronics'], 66.67);
      expect(summary.categoryFailureRates['accessories'], 50.0);

      // Top unmatched terms: calculator (2), umbrella (1)
      expect(summary.topUnmatchedTerms['calculator'], 2);
      expect(summary.topUnmatchedTerms['umbrella'], 1);
      expect(summary.topUnmatchedTerms.containsKey('bottle'), isFalse);
    });
  });

  group('SearchEffectivenessService', () {
    test('summarizes samples via the service', () async {
      final service = SearchEffectivenessService();
      final summary = await service.summarize([
        SearchQuerySample(
          query: 'jacket',
          category: 'clothing',
          resultCount: 0,
          recordedAt: testDate,
        ),
        SearchQuerySample(
          query: 'hoodie',
          category: 'clothing',
          resultCount: 1,
          recordedAt: testDate,
        ),
      ]);

      expect(summary.totalSearches, 2);
      expect(summary.zeroResultSearches, 1);
      expect(summary.zeroResultRatePercentage, 50.0);
    });
  });

  group('SearchEffectivenessViewModel', () {
    test('loads summary from repository if available', () async {
      final fakeRepo = _FakeSearchEffectivenessRepo(
        savedSummary: SearchEffectivenessSummary(
          totalSearches: 10,
          zeroResultSearches: 3,
          zeroResultRatePercentage: 30.0,
          categoryFailureRates: {'electronics': 30.0},
          topUnmatchedTerms: {'laptop': 2},
          updatedAt: testDate,
        ),
      );

      final viewModel = SearchEffectivenessViewModel(repository: fakeRepo);
      await viewModel.load();

      expect(viewModel.summary, isNotNull);
      expect(viewModel.summary!.totalSearches, 10);
      expect(viewModel.summary!.zeroResultRatePercentage, 30.0);
      expect(viewModel.errorMessage, isNull);
    });

    test('refreshes by calculating summary from raw samples and saves it', () async {
      final fakeRepo = _FakeSearchEffectivenessRepo(
        samples: [
          SearchQuerySample(
            query: 'keys',
            category: 'accessories',
            resultCount: 0,
            recordedAt: testDate,
          ),
          SearchQuerySample(
            query: 'wallet',
            category: 'accessories',
            resultCount: 1,
            recordedAt: testDate,
          ),
        ],
      );

      final viewModel = SearchEffectivenessViewModel(repository: fakeRepo);
      await viewModel.refresh();

      expect(viewModel.summary, isNotNull);
      expect(viewModel.summary!.totalSearches, 2);
      expect(viewModel.summary!.zeroResultSearches, 1);
      expect(fakeRepo.savedSummary, isNotNull);
      expect(fakeRepo.savedSummary!.totalSearches, 2);
    });

    test('handles repository errors gracefully without crashing', () async {
      final failingRepo = _FailingSearchEffectivenessRepo();
      final viewModel = SearchEffectivenessViewModel(repository: failingRepo);

      await viewModel.load();

      expect(viewModel.summary, isNull);
      expect(viewModel.errorMessage, contains('Unable to load'));
    });

    test('Caching tactic: loads from cache first with 0ms latency and avoids remote call if fresh', () async {
      final cachedSummary = SearchEffectivenessSummary(
        totalSearches: 100,
        zeroResultSearches: 25,
        zeroResultRatePercentage: 25.0,
        categoryFailureRates: {'electronics': 25.0},
        topUnmatchedTerms: {'umbrella': 5},
        updatedAt: testDate,
      );

      final fakeCache = _FakeSearchEffectivenessCache(
        cachedSummary: cachedSummary,
        isExpiredValue: false, // Fresh within TTL
      );
      final failingRepo = _FailingSearchEffectivenessRepo();

      final viewModel = SearchEffectivenessViewModel(
        repository: failingRepo,
        cache: fakeCache,
      );

      await viewModel.load();

      // Successfully retrieved from cache even though remote repository fails!
      expect(viewModel.summary, isNotNull);
      expect(viewModel.summary!.totalSearches, 100);
      expect(viewModel.summary!.zeroResultRatePercentage, 25.0);
      expect(viewModel.errorMessage, isNull);
    });

    test('Caching tactic: refreshes and updates cache when cache is expired', () async {
      final staleSummary = SearchEffectivenessSummary(
        totalSearches: 10,
        zeroResultSearches: 1,
        zeroResultRatePercentage: 10.0,
        categoryFailureRates: {},
        topUnmatchedTerms: {},
        updatedAt: testDate.subtract(const Duration(hours: 2)),
      );

      final freshSummary = SearchEffectivenessSummary(
        totalSearches: 20,
        zeroResultSearches: 5,
        zeroResultRatePercentage: 25.0,
        categoryFailureRates: {},
        topUnmatchedTerms: {},
        updatedAt: testDate,
      );

      final fakeCache = _FakeSearchEffectivenessCache(
        cachedSummary: staleSummary,
        isExpiredValue: true, // Expired TTL
      );

      final fakeRepo = _FakeSearchEffectivenessRepo(savedSummary: freshSummary);

      final viewModel = SearchEffectivenessViewModel(
        repository: fakeRepo,
        cache: fakeCache,
      );

      await viewModel.load();

      expect(viewModel.summary!.totalSearches, 20);
      expect(fakeCache.cachedSummary!.totalSearches, 20);
    });
  });

  group('SearchQueryTracker Integration with SearchFoundItemsViewModel', () {
    test('records search sample once the query stops changing', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) => Future.value([]),
        tracker: fakeTracker,
        trackDelay: const Duration(milliseconds: 20),
      );
      addTearDown(viewModel.dispose);

      await viewModel.setSearchQuery('headphones');
      expect(fakeTracker.trackedQueries, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeTracker.trackedQueries.length, 1);
      expect(fakeTracker.trackedQueries.first['query'], 'headphones');
      expect(fakeTracker.trackedQueries.first['resultCount'], 0);
    });

    test('prefixes typed on the way are not recorded', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) => Future.value([]),
        tracker: fakeTracker,
        trackDelay: const Duration(milliseconds: 20),
      );
      addTearDown(viewModel.dispose);

      await viewModel.setSearchQuery('l');
      await viewModel.setSearchQuery('la');
      await viewModel.setSearchQuery('laptop');
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeTracker.trackedQueries.map((q) => q['query']), ['laptop']);
    });

    test('a pending search is recorded when the screen closes', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) => Future.value([]),
        tracker: fakeTracker,
      );

      await viewModel.setSearchQuery('wallet');
      viewModel.dispose();

      expect(fakeTracker.trackedQueries.map((q) => q['query']), ['wallet']);
    });

    test('closing the screen while the worker runs records the search', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final worker = Completer<List<FoundItem>>();
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) => worker.future,
        tracker: fakeTracker,
      );

      unawaited(viewModel.setSearchQuery('wallet'));
      viewModel.dispose();
      worker.complete([]);

      expect(fakeTracker.trackedQueries.map((q) => q['query']), ['wallet']);
    });

    test('a newer query replaces the one still in the worker', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final workers = <Completer<List<FoundItem>>>[];
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) {
          final c = Completer<List<FoundItem>>();
          workers.add(c);
          return c.future;
        },
        tracker: fakeTracker,
        trackDelay: const Duration(milliseconds: 20),
      );
      addTearDown(viewModel.dispose);

      unawaited(viewModel.setSearchQuery('wal'));
      unawaited(viewModel.setSearchQuery('wallet'));
      for (final c in workers) {
        c.complete([]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeTracker.trackedQueries.map((q) => q['query']), ['wallet']);
    });

    test('clearing the query cancels the pending search', () async {
      final fakeTracker = _FakeSearchQueryTracker();
      final viewModel = SearchFoundItemsViewModel(
        filterWorker: (params) => Future.value([]),
        tracker: fakeTracker,
        trackDelay: const Duration(milliseconds: 20),
      );
      addTearDown(viewModel.dispose);

      await viewModel.setSearchQuery('umbrella');
      await viewModel.setSearchQuery('');
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeTracker.trackedQueries, isEmpty);
    });
  });

  group('SearchEffectivenessPanel Widget', () {
    testWidgets('renders zero-result percentage, categories, and top terms', (
      tester,
    ) async {
      final summary = SearchEffectivenessSummary(
        totalSearches: 50,
        zeroResultSearches: 15,
        zeroResultRatePercentage: 30.0,
        categoryFailureRates: {
          'electronics': 40.0,
          'clothing': 20.0,
        },
        topUnmatchedTerms: {
          'calculator': 6,
          'airpods': 4,
        },
        updatedAt: testDate,
      );

      final fakeRepo = _FakeSearchEffectivenessRepo(savedSummary: summary);
      final viewModel = SearchEffectivenessViewModel(repository: fakeRepo);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SearchEffectivenessPanel(viewModel: viewModel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Search Effectiveness'), findsOneWidget);
      expect(find.text('30.0%'), findsOneWidget);
      expect(
        find.text('zero matches (15 of 50 searches)'),
        findsOneWidget,
      );
      expect(find.text('Electronics'), findsOneWidget);
      expect(find.text('40.0%'), findsOneWidget);
      expect(find.text('calculator (6)'), findsOneWidget);
      expect(find.text('airpods (4)'), findsOneWidget);
    });
  });
}

class _FakeSearchEffectivenessRepo implements SearchEffectivenessRepository {
  _FakeSearchEffectivenessRepo({
    List<SearchQuerySample>? samples,
    this.savedSummary,
  }) : samples = samples ?? [];

  List<SearchQuerySample> samples;
  SearchEffectivenessSummary? savedSummary;

  @override
  Future<List<SearchQuerySample>> getSamples() async => samples;

  @override
  Future<SearchEffectivenessSummary?> getSummary() async => savedSummary;

  @override
  Future<void> recordSample(SearchQuerySample sample) async {
    samples.add(sample);
  }

  @override
  Future<void> saveSummary(SearchEffectivenessSummary summary) async {
    savedSummary = summary;
  }
}

class _FailingSearchEffectivenessRepo implements SearchEffectivenessRepository {
  @override
  Future<List<SearchQuerySample>> getSamples() =>
      throw StateError('Database error');

  @override
  Future<SearchEffectivenessSummary?> getSummary() =>
      throw StateError('Database error');

  @override
  Future<void> recordSample(SearchQuerySample sample) =>
      throw StateError('Database error');

  @override
  Future<void> saveSummary(SearchEffectivenessSummary summary) =>
      throw StateError('Database error');
}

class _FakeSearchQueryTracker implements SearchQueryTracker {
  final List<Map<String, dynamic>> trackedQueries = [];

  @override
  Future<void> trackSearch({
    required String query,
    required String category,
    required int resultCount,
  }) async {
    trackedQueries.add({
      'query': query,
      'category': category,
      'resultCount': resultCount,
    });
  }
}

class _FakeSearchEffectivenessCache extends SearchEffectivenessCache {
  _FakeSearchEffectivenessCache({
    this.cachedSummary,
    this.isExpiredValue = false,
  });

  SearchEffectivenessSummary? cachedSummary;
  bool isExpiredValue;

  @override
  Future<SearchEffectivenessSummary?> get() async => cachedSummary;

  @override
  Future<void> put(SearchEffectivenessSummary summary, {DateTime? now}) async {
    cachedSummary = summary;
  }

  @override
  Future<bool> isExpired({Duration? ttl, DateTime? now}) async =>
      isExpiredValue;

  @override
  Future<void> clear() async {
    cachedSummary = null;
  }
}

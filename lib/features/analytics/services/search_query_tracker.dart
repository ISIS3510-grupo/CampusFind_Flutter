import '../domain/search_effectiveness_repository.dart';
import '../domain/search_query_sample.dart';

abstract class SearchQueryTracker {
  Future<void> trackSearch({
    required String query,
    required String category,
    required int resultCount,
  });
}

class DefaultSearchQueryTracker implements SearchQueryTracker {
  const DefaultSearchQueryTracker({required this.repository});

  final SearchEffectivenessRepository repository;

  @override
  Future<void> trackSearch({
    required String query,
    required String category,
    required int resultCount,
  }) async {
    try {
      await repository.recordSample(
        SearchQuerySample(
          query: query,
          category: category,
          resultCount: resultCount,
          recordedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      // Analytics failures should never crash search experience.
    }
  }
}

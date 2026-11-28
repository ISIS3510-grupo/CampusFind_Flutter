import 'search_effectiveness_summary.dart';
import 'search_query_sample.dart';

abstract class SearchEffectivenessRepository {
  Future<void> recordSample(SearchQuerySample sample);
  Future<List<SearchQuerySample>> getSamples();
  Future<SearchEffectivenessSummary?> getSummary();
  Future<void> saveSummary(SearchEffectivenessSummary summary);
}

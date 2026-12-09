import 'dart:io';
import 'dart:isolate';

import '../domain/search_effectiveness_summary.dart';
import '../domain/search_query_sample.dart';

typedef SearchEffectivenessSummarizer = Future<SearchEffectivenessSummary> Function(
  List<SearchQuerySample> samples,
);

class SearchEffectivenessService {
  SearchEffectivenessService({SearchEffectivenessSummarizer? summarizer})
      : _summarizer = summarizer ?? _summarizeInIsolate;

  final SearchEffectivenessSummarizer _summarizer;

  Future<SearchEffectivenessSummary> summarize(List<SearchQuerySample> samples) =>
      _summarizer(samples);

  static Future<SearchEffectivenessSummary> _summarizeInIsolate(
    List<SearchQuerySample> samples,
  ) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Future.value(computeSearchEffectiveness(samples));
    }
    return Isolate.run(() => computeSearchEffectiveness(samples));
  }
}

// Pure top-level aggregation function free of Flutter/Firebase dependencies.
SearchEffectivenessSummary computeSearchEffectiveness(
  List<SearchQuerySample> samples, {
  DateTime? now,
}) {
  if (samples.isEmpty) return SearchEffectivenessSummary.empty;

  final total = samples.length;
  final zeroResultSamples = samples.where((s) => s.resultCount == 0).toList();
  final zeroResultCount = zeroResultSamples.length;
  final zeroResultPercentage = (zeroResultCount / total) * 100.0;

  // Breakdown by category
  final categoryTotals = <String, int>{};
  final categoryZeros = <String, int>{};
  for (final s in samples) {
    final cat = s.category.isEmpty ? 'all' : s.category.toLowerCase();
    categoryTotals[cat] = (categoryTotals[cat] ?? 0) + 1;
    if (s.resultCount == 0) {
      categoryZeros[cat] = (categoryZeros[cat] ?? 0) + 1;
    }
  }

  final categoryRates = <String, double>{};
  categoryTotals.forEach((cat, catTotal) {
    final zeros = categoryZeros[cat] ?? 0;
    categoryRates[cat] = (zeros / catTotal) * 100.0;
  });

  // Top unmatched terms
  final termCounts = <String, int>{};
  for (final s in zeroResultSamples) {
    final term = s.query.trim().toLowerCase();
    if (term.isNotEmpty) {
      termCounts[term] = (termCounts[term] ?? 0) + 1;
    }
  }

  final sortedEntries = termCounts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final topTerms = <String, int>{};
  for (final entry in sortedEntries.take(5)) {
    topTerms[entry.key] = entry.value;
  }

  return SearchEffectivenessSummary(
    totalSearches: total,
    zeroResultSearches: zeroResultCount,
    zeroResultRatePercentage: double.parse(zeroResultPercentage.toStringAsFixed(2)),
    categoryFailureRates: categoryRates.map(
      (k, v) => MapEntry(k, double.parse(v.toStringAsFixed(2))),
    ),
    topUnmatchedTerms: topTerms,
    updatedAt: now ?? DateTime.now(),
  );
}

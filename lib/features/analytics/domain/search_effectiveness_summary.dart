import 'package:cloud_firestore/cloud_firestore.dart';

class SearchEffectivenessSummary {
  const SearchEffectivenessSummary({
    required this.totalSearches,
    required this.zeroResultSearches,
    required this.zeroResultRatePercentage,
    required this.categoryFailureRates,
    required this.topUnmatchedTerms,
    required this.updatedAt,
  });

  final int totalSearches;
  final int zeroResultSearches;
  final double zeroResultRatePercentage;
  final Map<String, double> categoryFailureRates;
  final Map<String, int> topUnmatchedTerms;
  final DateTime updatedAt;

  static final empty = SearchEffectivenessSummary(
    totalSearches: 0,
    zeroResultSearches: 0,
    zeroResultRatePercentage: 0.0,
    categoryFailureRates: const {},
    topUnmatchedTerms: const {},
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );

  Map<String, dynamic> toMap() => {
    'totalSearches': totalSearches,
    'zeroResultSearches': zeroResultSearches,
    'zeroResultRatePercentage': zeroResultRatePercentage,
    'categoryFailureRates': categoryFailureRates,
    'topUnmatchedTerms': topUnmatchedTerms,
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  factory SearchEffectivenessSummary.fromMap(Map<String, dynamic> map) {
    final rawDate = map['updatedAt'];
    final date = rawDate is Timestamp
        ? rawDate.toDate()
        : rawDate is String
            ? DateTime.tryParse(rawDate) ?? DateTime.now()
            : DateTime.now();

    final rawRates = map['categoryFailureRates'];
    final categoryRates = <String, double>{};
    if (rawRates is Map) {
      for (final entry in rawRates.entries) {
        if (entry.value is num) {
          categoryRates[entry.key.toString()] = (entry.value as num).toDouble();
        }
      }
    }

    final rawTerms = map['topUnmatchedTerms'];
    final unmatchedTerms = <String, int>{};
    if (rawTerms is Map) {
      for (final entry in rawTerms.entries) {
        if (entry.value is num) {
          unmatchedTerms[entry.key.toString()] = (entry.value as num).toInt();
        }
      }
    }

    return SearchEffectivenessSummary(
      totalSearches: (map['totalSearches'] as num?)?.toInt() ?? 0,
      zeroResultSearches: (map['zeroResultSearches'] as num?)?.toInt() ?? 0,
      zeroResultRatePercentage:
          (map['zeroResultRatePercentage'] as num?)?.toDouble() ?? 0.0,
      categoryFailureRates: categoryRates,
      topUnmatchedTerms: unmatchedTerms,
      updatedAt: date,
    );
  }
}

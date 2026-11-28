import 'package:cloud_firestore/cloud_firestore.dart';

class SearchQuerySample {
  const SearchQuerySample({
    required this.query,
    required this.category,
    required this.resultCount,
    required this.recordedAt,
  });

  final String query;
  final String category;
  final int resultCount;
  final DateTime recordedAt;

  Map<String, dynamic> toMap() => {
    'query': query,
    'category': category.toLowerCase(),
    'resultCount': resultCount,
    'recordedAt': Timestamp.fromDate(recordedAt),
  };

  factory SearchQuerySample.fromMap(Map<String, dynamic> map) {
    final rawDate = map['recordedAt'];
    final date = rawDate is Timestamp
        ? rawDate.toDate()
        : rawDate is String
            ? DateTime.tryParse(rawDate) ?? DateTime.now()
            : DateTime.now();

    return SearchQuerySample(
      query: (map['query'] as String?) ?? '',
      category: ((map['category'] as String?) ?? 'all').toLowerCase(),
      resultCount: (map['resultCount'] as num?)?.toInt() ?? 0,
      recordedAt: date,
    );
  }
}

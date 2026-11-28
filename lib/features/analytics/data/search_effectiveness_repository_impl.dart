import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/search_effectiveness_repository.dart';
import '../domain/search_effectiveness_summary.dart';
import '../domain/search_query_sample.dart';

class SearchEffectivenessRepositoryImpl implements SearchEffectivenessRepository {
  const SearchEffectivenessRepositoryImpl({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<void> recordSample(SearchQuerySample sample) async {
    await _db.collection('searchQueryMetrics').add(sample.toMap());
  }

  @override
  Future<List<SearchQuerySample>> getSamples() async {
    final snapshot = await _db
        .collection('searchQueryMetrics')
        .orderBy('recordedAt', descending: true)
        .limit(500)
        .get();

    return snapshot.docs
        .map((doc) => SearchQuerySample.fromMap(doc.data()))
        .toList();
  }

  @override
  Future<SearchEffectivenessSummary?> getSummary() async {
    final doc =
        await _db.collection('analytics').doc('searchEffectiveness').get();
    if (!doc.exists || doc.data() == null) return null;
    return SearchEffectivenessSummary.fromMap(doc.data()!);
  }

  @override
  Future<void> saveSummary(SearchEffectivenessSummary summary) async {
    await _db
        .collection('analytics')
        .doc('searchEffectiveness')
        .set(summary.toMap());
  }
}

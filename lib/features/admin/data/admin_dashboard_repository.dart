import 'dart:convert';
import 'dart:isolate';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sqflite/sqflite.dart';

import '../domain/admin_dashboard_data.dart';
import '../domain/office_activity.dart';
import 'admin_local_database.dart';

// Reads the admin dashboard (A01) from Firestore and computes the Sprint 4 BQ.
abstract class AdminDashboardRepository {
  Future<AdminDashboardData> fetch();
}

class FirestoreAdminDashboardRepository implements AdminDashboardRepository {
  FirestoreAdminDashboardRepository({
    FirebaseFirestore? firestore,
    this.periodDays = 60,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  // Window of the BQ: the last weeks of the semester.
  final int periodDays;

  @override
  Future<AdminDashboardData> fetch() async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final since = Timestamp.fromDate(now.subtract(Duration(days: periodDays)));
    const server = GetOptions(source: Source.server);

    // The reads are independent, so they run at the same time.
    final results = await Future.wait<Object>([
      _firestore
          .collection('foundItems')
          .where(
            'createdAt',
            isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay),
          )
          .count()
          .get(source: AggregateSource.server),
      _firestore
          .collection('claims')
          .where('status', isEqualTo: 'pending')
          .get(server),
      _firestore
          .collection('matches')
          .where(
            'createdAt',
            isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay),
          )
          .count()
          .get(source: AggregateSource.server),
      _firestore
          .collection('foundItems')
          .where('createdAt', isGreaterThanOrEqualTo: since)
          .get(server),
      _firestore
          .collection('claims')
          .where('createdAt', isGreaterThanOrEqualTo: since)
          .get(server),
    ]);

    final input = OfficeActivityInput(
      foundMillis: _millis(results[3] as QuerySnapshot<Map<String, dynamic>>),
      claimMillis: _millis(results[4] as QuerySnapshot<Map<String, dynamic>>),
      days: periodDays,
    );
    // Multithreading: the grouping runs in a worker isolate, the UI thread only
    // receives the finished grid.
    final activity = await Isolate.run(() => computeOfficeActivity(input));

    final pending = results[1] as QuerySnapshot<Map<String, dynamic>>;
    return AdminDashboardData(
      newFoundToday: (results[0] as AggregateQuerySnapshot).count ?? 0,
      matchesToday: (results[2] as AggregateQuerySnapshot).count ?? 0,
      pendingClaims: pending.size,
      recentClaims: await _recentClaims(pending.docs),
      activity: activity,
      updatedAt: now,
    );
  }

  // The three newest pending claims, with the item title, photo and the name
  // of the student, read in parallel.
  Future<List<PendingClaimSummary>> _recentClaims(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    DateTime created(QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
        (doc.data()['createdAt'] as Timestamp?)?.toDate() ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final newest = [...docs]..sort((a, b) => created(b).compareTo(created(a)));
    return Future.wait([
      for (final doc in newest.take(3)) _summary(doc, created(doc)),
    ]);
  }

  Future<PendingClaimSummary> _summary(
    QueryDocumentSnapshot<Map<String, dynamic>> claim,
    DateTime createdAt,
  ) async {
    final data = claim.data();
    final itemId = (data['foundItemId'] as String?) ?? '';
    final uid = (data['claimantUid'] as String?) ?? '';
    Map<String, dynamic>? item;
    Map<String, dynamic>? user;
    try {
      final reads = await Future.wait([
        _firestore.collection('foundItems').doc(itemId).get(),
        _firestore.collection('users').doc(uid).get(),
      ]);
      item = reads[0].data();
      user = reads[1].data();
    } catch (_) {}
    final name = (user?['displayName'] as String?)?.trim();
    final email = user?['email'] as String?;
    return PendingClaimSummary(
      claimId: claim.id,
      reportId: (data['reportId'] as String?) ?? '',
      foundItemId: itemId,
      itemTitle: (item?['title'] as String?) ?? 'Found item',
      claimantName: name != null && name.isNotEmpty
          ? name
          : (email?.split('@').first ?? 'Student'),
      createdAt: createdAt,
      photoPath: item?['photoPath'] as String?,
    );
  }

  static List<int> _millis(QuerySnapshot<Map<String, dynamic>> snapshot) => [
    for (final doc in snapshot.docs)
      if (doc.data()['createdAt'] case final Timestamp value)
        value.millisecondsSinceEpoch,
  ];
}

// Last dashboard shown, stored in SQLite (dashboard_snapshot table).
abstract class AdminDashboardSnapshotStore {
  Future<AdminDashboardData?> read(String adminUid);
  Future<void> write(String adminUid, AdminDashboardData data);
}

class SqfliteAdminDashboardSnapshotStore
    implements AdminDashboardSnapshotStore {
  SqfliteAdminDashboardSnapshotStore({Future<Database> Function()? database})
    : _database = database ?? AdminLocalDatabase.open;

  final Future<Database> Function() _database;

  static const _table = AdminLocalDatabase.snapshotTable;

  // One snapshot per admin, so another staff member on the same phone never
  // sees numbers loaded with someone else's session.
  static String _key(String uid) => 'admin_dashboard_$uid';

  @override
  Future<AdminDashboardData?> read(String adminUid) async {
    final db = await _database();
    final rows = await db.query(
      _table,
      where: 'key = ?',
      whereArgs: [_key(adminUid)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      return AdminDashboardData.fromJson(
        jsonDecode(rows.first['value']! as String) as Map<String, Object?>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String adminUid, AdminDashboardData data) async {
    final db = await _database();
    await db.insert(_table, {
      'key': _key(adminUid),
      'value': jsonEncode(data.toJson()),
      'updated_at': data.updatedAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

import 'dart:async';

import 'package:campusfind_flutter/core/data/found_item_repository.dart';
import 'package:campusfind_flutter/core/data/lost_report_repository.dart';
import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/data_sources/item_remote_data_source.dart';
import 'package:campusfind_flutter/features/analytics/services/report_registration_performance_tracker.dart';
import 'package:campusfind_flutter/features/reports/presentation/report_item_screen.dart';
import 'package:campusfind_flutter/models/campus_locations.dart';
import 'package:campusfind_flutter/models/item_model.dart';
import 'package:campusfind_flutter/services/location_service.dart';
import 'package:campusfind_flutter/viewmodels/item_viewmodel.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'support/auth_fakes.dart';
import 'support/firestore_fakes.dart';
import 'support/registration_time_fakes.dart';
import 'support/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  for (final type in ['found', 'lost']) {
    test(
      '$type registration writes the exact shared schema and uses the real tracker',
      () async {
        final database = FakeFirestore(
          documents: {
            'appConfig/general': {'currentSemesterId': '2027-1'},
          },
        );
        final metrics = FakeRegistrationMetricRepository();
        final clock = Stopwatch();
        final model = _model(database, metrics, _Location(), clock: clock);
        addTearDown(model.dispose);
        model.selectLocation(_building);
        expect(
          await _report(
            model,
            reportType: type,
            description: 'Black calculator',
          ),
          isTrue,
        );
        expect(clock.isRunning, isFalse);
        expect(model.isLoading, isFalse);
        expect(metrics.records, [
          {'reportType': type, 'durationMs': clock.elapsedMilliseconds},
        ]);

        final collection = type == 'found' ? 'foundItems' : 'lostReports';
        final expected = <String, dynamic>{
          'category': 'electronics',
          'title': 'Calculator',
          'locationName': 'Current location',
          'latitude': 4.6014,
          'longitude': -74.0661,
          if (type == 'found') ...{
            'reporterUid': 'student-1',
            'publicDescription': 'Black calculator',
            'status': 'available',
            'semesterId': '2027-1',
            'donationEligible': false,
            'donationStatus': 'none',
            'createdAt': FieldValue.serverTimestamp(),
          } else ...{
            'ownerUid': 'student-1',
            'description': 'Black calculator',
            'status': 'reported',
            'reportedAt': FieldValue.serverTimestamp(),
            'statusChangedAt': FieldValue.serverTimestamp(),
          },
        };
        expect(database.documentWrites, [
          {'path': '$collection/auto-1', 'data': expected},
        ]);
        expect(
          database.documentReads,
          type == 'found' ? ['appConfig/general'] : isEmpty,
        );

        // Simulate server timestamp resolution, then use the existing read repository.
        final timestamp = Timestamp.fromDate(DateTime.utc(2026, 10, 1));
        database.documents['$collection/auto-1'] = expected.map(
          (key, value) =>
              MapEntry(key, value is FieldValue ? timestamp : value),
        );
        if (type == 'found') {
          final item = (await FoundItemRepository(
            firestore: database,
          ).getAvailableItems()).single;
          expect(item.reporterUid, 'student-1');
          expect(item.publicDescription, 'Black calculator');
          expect(item.photoPath, isNull);
        } else {
          final report = await LostReportRepository(firestore: database)
              .getActiveReport('student-1');
          expect(report!.status, 'reported');
          expect(report.statusChangedAt, timestamp.toDate());
          expect(report.foundAt, isNull);
        }
        expect(
          database.documents.keys.any((path) => path.startsWith('items/')),
          isFalse,
        );
      },
    );
  }

  test('missing auth, invalid type, no building and write failures create no successful metric', () async {
    for (final failure in ['auth', 'type', 'building', 'write']) {
      final database = FakeFirestore(
        writeErrors: failure == 'write'
            ? {'lostReports/auto-1': StateError('write failed')}
            : {},
      );
      final metrics = FakeRegistrationMetricRepository();
      final gps = _Location();
      final model = _model(
        database,
        metrics,
        gps,
        authenticated: failure != 'auth',
      );
      addTearDown(model.dispose);
      if (failure != 'building') model.selectLocation(_building);
      expect(
        await _report(
          model,
          reportType: failure == 'type' ? 'invalid' : 'lost',
        ),
        isFalse,
        reason: failure,
      );
      expect(model.errorMessage, isNotEmpty, reason: failure);
      expect(model.isLoading, isFalse);
      expect(metrics.records, isEmpty, reason: failure);
      expect(database.documents, isEmpty, reason: failure);
      // Saving uses the selected building, never a new GPS read.
      expect(gps.calls, 0, reason: failure);
    }
    final database = FakeFirestore();
    await expectLater(
      _insert(ItemRemoteDataSource(firestore: database), reportType: 'invalid'),
      throwsA('Expected found or lost'),
    );
    expect(database.documentWrites, isEmpty);
  });

  test('found semester falls back when config is missing or invalid', () async {
    for (final value in [null, '', 'invalid', '2026-3', 2026]) {
      final database = FakeFirestore(
        documents: {
          if (value != null) 'appConfig/general': {'currentSemesterId': value},
        },
      );
      await _insert(
        ItemRemoteDataSource(firestore: database),
        reportType: 'found',
      );
      expect(database.documents['foundItems/auto-1']!['semesterId'], '2026-2');
    }
  });

  testWidgets(
    'form has no email, validates before submission and passes lost type',
    (tester) async {
      final database = FakeFirestore();
      final metrics = FakeRegistrationMetricRepository();
      final model = _model(database, metrics, _Location());
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: model,
          child: const MaterialApp(home: ReportItemScreen(reportType: 'lost')),
        ),
      );
      expect(find.text('Report Lost Item'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(3));
      expect(find.text('Correo Uniandes'), findsNothing);
      final submitButton = find.byType(ElevatedButton);
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(database.documentWrites, isEmpty);
      expect(metrics.records, isEmpty);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Calculator');
      await tester.enterText(fields.at(1), 'Black');
      await tester.enterText(fields.at(2), 'electronics');
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();
      expect(database.documentWrites.single['path'], 'lostReports/auto-1');
      expect(metrics.records.single['reportType'], 'lost');
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shows offline notice when campus locations fail to load',
    (tester) async {
      final database = FakeFirestore(
        errors: {
          'campusLocations': StateError('network unreachable'),
        },
      );
      final metrics = FakeRegistrationMetricRepository();
      final model = _model(database, metrics, _Location());
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: model,
          child: const MaterialApp(home: ReportItemScreen(reportType: 'found')),
        ),
      );
      await tester.pumpAndSettle();
      expect(model.isOffline, isTrue);
      expect(
        find.text('Offline: using local campus locations'),
        findsOneWidget,
      );
    },
  );
}

const _building = CampusLocation(
  id: 'ML',
  name: 'Current location',
  latitude: 4.6014,
  longitude: -74.0661,
);

// reportItem and insertItem answer through callbacks; these helpers turn the
// callbacks into Futures so each test can await the result.
Future<bool> _report(
  ItemViewModel model, {
  required String reportType,
  String description = 'Black',
}) {
  final done = Completer<bool>();
  model.reportItem(
    reportType: reportType,
    title: 'Calculator',
    description: description,
    category: 'electronics',
    onDone: done.complete,
  );
  return done.future;
}

Future<void> _insert(
  ItemRemoteDataSource dataSource, {
  required String reportType,
}) {
  final done = Completer<void>();
  dataSource.insertItem(
    _item(),
    reportType: reportType,
    userUid: 'student-1',
    onSuccess: done.complete,
    onError: done.completeError,
  );
  return done.future;
}

ItemModel _item() => ItemModel(
  title: 'Calculator',
  description: 'Black',
  category: 'electronics',
  location: const GeoPoint(4.6014, -74.0661),
);

ItemViewModel _model(
  FakeFirestore database,
  FakeRegistrationMetricRepository metrics,
  _Location gps, {
  bool authenticated = true,
  Stopwatch? clock,
  ConnectivityService? connectivity,
}) {
  final user = FakeFirebaseUser(uid: 'student-1');
  final auth = FakeFirebaseAuthClient(signInUser: user)
    ..currentUser = authenticated ? user : null;
  return ItemViewModel(
    itemRemoteDataSource: ItemRemoteDataSource(firestore: database),
    firebaseAuth: auth,
    locationService: gps,
    connectivity: connectivity ?? _FakeConnectivity(),
    tracker: ReportRegistrationPerformanceTracker(
      repository: metrics,
      createStopwatch: () => clock ?? Stopwatch(),
    ),
  );
}

class _FakeConnectivity implements ConnectivityService {
  _FakeConnectivity();

  bool online = true;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

class _Location extends LocationService {
  int calls = 0;
  @override
  void getCurrentLocation(void Function(Position? position) onResult) {
    calls++;
    onResult(_Position());
  }
}

class _Position extends Fake implements Position {
  @override
  double get latitude => 4.6014;
  @override
  double get longitude => -74.0661;
}

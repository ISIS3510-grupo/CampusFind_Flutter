import 'package:campusfind_flutter/core/data/found_item_repository.dart';
import 'package:campusfind_flutter/core/data/lost_report_repository.dart';
import 'package:campusfind_flutter/features/admin/data/admin_records_local_storage.dart';
import 'package:campusfind_flutter/features/admin/data/pending_claim_repository.dart';
import 'package:campusfind_flutter/features/admin/domain/admin_record_item.dart';
import 'package:campusfind_flutter/features/admin/presentation/admin_search_records_screen.dart';
import 'package:campusfind_flutter/features/admin/viewmodel/admin_search_records_view_model.dart';
import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/features/auth/data/auth_service.dart';
import 'package:campusfind_flutter/features/found_inventory/data/firestore_found_inventory_repository.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_cache.dart';
import 'package:campusfind_flutter/features/found_inventory/presentation/found_inventory_detail_screen.dart';
import 'package:campusfind_flutter/features/found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/firestore_fakes.dart';
import 'support/test_fonts.dart';

void main() {
  setUpAll(loadTestFonts);

  final dateSep9 = DateTime.utc(2026, 9, 9, 14, 0);
  final dateSep10 = DateTime.utc(2026, 9, 10, 10, 30);
  final dateSep11 = DateTime.utc(2026, 9, 11, 16, 45);

  Map<String, dynamic> foundData({
    required String title,
    required String reporterUid,
    required String location,
    required DateTime date,
    String description = 'Details',
    String category = 'electronics',
    String status = 'available',
  }) => {
    'reporterUid': reporterUid,
    'title': title,
    'category': category,
    'locationName': location,
    'publicDescription': description,
    'status': status,
    'semesterId': '2026-2',
    'donationEligible': false,
    'donationStatus': 'none',
    'createdAt': Timestamp.fromDate(date),
  };

  Map<String, dynamic> lostData({
    required String title,
    required String ownerUid,
    required String location,
    required DateTime date,
    String description = 'Details',
    String category = 'accessories',
    String status = 'found',
  }) => {
    'ownerUid': ownerUid,
    'title': title,
    'category': category,
    'locationName': location,
    'description': description,
    'status': status,
    'reportedAt': Timestamp.fromDate(date),
    'statusChangedAt': Timestamp.fromDate(date),
  };

  FakeFirestore makeDatabase() {
    return FakeFirestore(
      documents: {
        'foundItems/found-1': foundData(
          title: 'Scientific calculator',
          reporterUid: 'Nicolas',
          location: 'ML',
          date: dateSep9,
          description: 'Casio fx-991LA Plus',
        ),
        'foundItems/found-2': foundData(
          title: 'Laptop charger',
          reporterUid: 'Andrea',
          location: 'Library',
          date: dateSep10,
          description: 'Dell 65W USB-C',
        ),
        'foundItems/found-3': foundData(
          title: 'Black USB-C charger',
          reporterUid: '',
          location: 'Library',
          date: dateSep11,
          description: 'Anker fast charger',
        ),
        'lostReports/lost-1': lostData(
          title: 'Brown leather wallet',
          ownerUid: 'Camilo',
          location: 'SD Building',
          date: dateSep9,
          description: 'Contains ID card',
          status: 'reported', // A pending claim, not status, controls A03.
        ),
        'lostReports/lost-2': lostData(
          title: 'Car keys',
          ownerUid: 'Maria',
          location: 'W Building',
          date: dateSep11,
          description: 'Renault key fob',
          status: 'ready_for_pickup',
        ),
        'lostReports/lost-3': lostData(
          title: 'Backpack',
          ownerUid: 'Juan',
          location: 'ML Building',
          date: dateSep11,
          description: 'Blue Jansport',
          status: 'reported', // No pending claim.
        ),
        'claims/claim-1': {
          'reportId': 'lost-1',
          'foundItemId': 'found-1',
          'claimantUid': 'Camilo',
          'status': 'pending',
        },
        'claims/claim-2': {
          'reportId': 'lost-2',
          'foundItemId': 'found-2',
          'claimantUid': 'Maria',
          'status': 'pending',
        },
        'claims/claim-1b': {
          'reportId': 'lost-1',
          'foundItemId': 'found-3',
          'claimantUid': 'Camilo',
          'status': 'pending',
        },
      },
    );
  }

  group('AdminSearchRecordsViewModel', () {
    test(
      'loads found items and lost reports, defaults to found inventory tab',
      () async {
        final db = makeDatabase();
        final viewModel = AdminSearchRecordsViewModel(
          foundItemRepository: FoundItemRepository(firestore: db),
          lostReportRepository: LostReportRepository(firestore: db),
          pendingClaimRepository: PendingClaimRepository(firestore: db),
        );

        await viewModel.loadRecords();

        expect(viewModel.selectedTab, AdminRecordType.foundInventory);
        // 3 found items
        expect(viewModel.records.length, 3);
        expect(
          viewModel.records.map((r) => r.title),
          containsAll([
            'Scientific calculator',
            'Laptop charger',
            'Black USB-C charger',
          ]),
        );
      },
    );

    test('switches tab to lost reports', () async {
      final db = makeDatabase();
      final viewModel = AdminSearchRecordsViewModel(
        foundItemRepository: FoundItemRepository(firestore: db),
        lostReportRepository: LostReportRepository(firestore: db),
        pendingClaimRepository: PendingClaimRepository(firestore: db),
      );

      await viewModel.loadRecords();
      expect(viewModel.records.length, 3);

      await viewModel.selectTab(AdminRecordType.lostReport);
      expect(viewModel.selectedTab, AdminRecordType.lostReport);
      expect(viewModel.records.length, 2);
      expect(
        viewModel.records.map((r) => r.title),
        containsAll(['Brown leather wallet', 'Car keys']),
      );
    });

    test(
      'deduplicates pending claims and excludes finalized reports',
      () async {
        final db = makeDatabase();
        db.documents['lostReports/lost-2']!['status'] = 'claimed';
        final viewModel = AdminSearchRecordsViewModel(
          foundItemRepository: FoundItemRepository(firestore: db),
          lostReportRepository: LostReportRepository(firestore: db),
          pendingClaimRepository: PendingClaimRepository(firestore: db),
        );
        addTearDown(viewModel.dispose);
        await viewModel.loadRecords();
        await viewModel.selectTab(AdminRecordType.lostReport);
        expect(viewModel.records.map((record) => record.id), ['lost-1']);

        db.documents['claims/claim-1']!['status'] = 'rejected';
        db.documents['claims/claim-1b']!['status'] = 'delivered';
        await viewModel.loadRecords();
        expect(viewModel.records, isEmpty);
      },
    );

    test('filters records by query matching title, location, description or author', () async {
      final db = makeDatabase();
      final viewModel = AdminSearchRecordsViewModel(
        foundItemRepository: FoundItemRepository(firestore: db),
        lostReportRepository: LostReportRepository(firestore: db),
        pendingClaimRepository: PendingClaimRepository(firestore: db),
      );

      await viewModel.loadRecords();

      // Search by author
      viewModel.setSearchQuery('Nicolas');
      expect(viewModel.records.length, 1);
      expect(viewModel.records.first.title, 'Scientific calculator');

      // Search by location
      viewModel.setSearchQuery('Library');
      expect(viewModel.records.length, 2);

      // Search by description detail
      viewModel.setSearchQuery('Anker');
      expect(viewModel.records.length, 1);
      expect(viewModel.records.first.title, 'Black USB-C charger');

      // Clear search
      viewModel.setSearchQuery('');
      expect(viewModel.records.length, 3);
    });

    test('staff can search records by the reporter email', () async {
      final db = makeDatabase();
      final viewModel = AdminSearchRecordsViewModel(
        foundItemRepository: FoundItemRepository(firestore: db),
        lostReportRepository: LostReportRepository(firestore: db),
        pendingClaimRepository: PendingClaimRepository(firestore: db),
        loadUserEmails: () async => {'Nicolas': 'n.martinez@uniandes.edu.co'},
      );

      await viewModel.loadRecords();

      await viewModel.setSearchQuery('n.martinez@uniandes');
      expect(viewModel.records.length, 1);
      expect(viewModel.records.first.title, 'Scientific calculator');
      expect(viewModel.records.first.author, 'n.martinez@uniandes.edu.co');
    });

    test('multithreading: computeFilteredAdminRecords and worker isolate execute properly', () async {
      final db = makeDatabase();
      bool workerExecuted = false;

      final viewModel = AdminSearchRecordsViewModel(
        foundItemRepository: FoundItemRepository(firestore: db),
        lostReportRepository: LostReportRepository(firestore: db),
        pendingClaimRepository: PendingClaimRepository(firestore: db),
        filterWorker: (params) async {
          workerExecuted = true;
          return computeFilteredAdminRecords(params);
        },
      );

      await viewModel.loadRecords();
      expect(workerExecuted, isTrue);

      workerExecuted = false;
      await viewModel.setSearchQuery('calculator');
      expect(workerExecuted, isTrue);
      expect(viewModel.records.single.title, 'Scientific calculator');
    });

    test(
      'local storage: persists and restores records for offline availability',
      () async {
        final db = makeDatabase();
        final storage = _FakeLocalStorage();

        final viewModel1 = AdminSearchRecordsViewModel(
          foundItemRepository: FoundItemRepository(firestore: db),
          lostReportRepository: LostReportRepository(firestore: db),
          pendingClaimRepository: PendingClaimRepository(firestore: db),
          localStorage: storage,
        );

        await viewModel1.loadRecords();
        // 3 found items + 2 lost reports with Claim available (Backpack with status 'reported' is excluded)
        expect(storage.savedList.length, 5);

        // Loading when network is offline/unavailable restores cached items from local storage:
        final offlineDb = FakeFirestore(
          errors: {'foundItems': StateError('network unreachable')},
        );
        final viewModel2 = AdminSearchRecordsViewModel(
          foundItemRepository: FoundItemRepository(firestore: offlineDb),
          lostReportRepository: LostReportRepository(firestore: offlineDb),
          pendingClaimRepository: PendingClaimRepository(firestore: offlineDb),
          localStorage: storage,
        );

        await viewModel2.loadRecords();
        expect(viewModel2.records.length, 3); // 3 found items in default tab
        await viewModel2.selectTab(AdminRecordType.lostReport);
        expect(viewModel2.records.length, 2); // 2 claim-available lost reports
      },
    );
  });

  group('AdminSearchRecordsScreen Widget', () {
    testWidgets(
      'found record opens A05 and returning preserves search and cache',
      (tester) async {
        final db = makeDatabase();
        db.documents['foundItemPrivate/found-1'] = {
          'privateCharacteristics': 'Scratch near screen',
        };
        final searchModel = AdminSearchRecordsViewModel(
          foundItemRepository: FoundItemRepository(firestore: db),
          lostReportRepository: LostReportRepository(firestore: db),
          pendingClaimRepository: PendingClaimRepository(firestore: db),
          localStorage: _FakeLocalStorage(),
        );
        addTearDown(searchModel.dispose);
        await searchModel.loadRecords();
        final detailRepository = FirestoreFoundInventoryRepository(
          firestore: db,
          cache: FoundInventoryCache(),
        );
        final detailModels = <FoundInventoryDetailViewModel>[];
        addTearDown(() {
          for (final model in detailModels) {
            model.dispose();
          }
        });
        final openedIds = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            home: AdminSearchRecordsScreen(
              viewModel: searchModel,
              foundInventoryDetailBuilder: (id) {
                openedIds.add(id);
                final model = FoundInventoryDetailViewModel(
                  repository: detailRepository,
                  authService: _AdminAuth(),
                  connectivity: _OnlineConnectivity(),
                );
                detailModels.add(model);
                return FoundInventoryDetailScreen(itemId: id, viewModel: model);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'calculator');
        await tester.pumpAndSettle();
        expect(searchModel.records.single.id, 'found-1');

        for (var visit = 0; visit < 2; visit++) {
          await tester.tap(find.text('Scientific calculator'));
          await tester.pumpAndSettle();
          expect(find.byType(FoundInventoryDetailScreen), findsOneWidget);
          expect(find.text('Scratch near screen'), findsOneWidget);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(searchModel.selectedTab, AdminRecordType.foundInventory);
          expect(searchModel.searchQuery, 'calculator');
          expect(find.text('calculator'), findsOneWidget);
          expect(find.text('Scientific calculator'), findsOneWidget);
        }
        expect(openedIds, ['found-1', 'found-1']);
        expect(
          db.documentReads.where((path) => path == 'foundItems/found-1').length,
          1,
        );
        expect(
          db.documentReads
              .where((path) => path == 'foundItemPrivate/found-1')
              .length,
          2,
        );
      },
    );

    testWidgets('renders A03 mockup layout and responds to interactions', (
      tester,
    ) async {
      final db = makeDatabase();
      final storage = _FakeLocalStorage();
      final viewModel = AdminSearchRecordsViewModel(
        foundItemRepository: FoundItemRepository(firestore: db),
        lostReportRepository: LostReportRepository(firestore: db),
        pendingClaimRepository: PendingClaimRepository(firestore: db),
        localStorage: storage,
      );
      await viewModel.loadRecords();

      await tester.pumpWidget(
        MaterialApp(
          home: AdminSearchRecordsScreen(
            viewModel: viewModel,
            claimReviewBuilder: (id) => Scaffold(
              body: Column(
                children: [
                  Text('Review $id'),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () {
                        db.documents['claims/claim-1']!['status'] = 'delivered';
                        db.documents['claims/claim-1b']!['status'] = 'rejected';
                        Navigator.of(context).pop(true);
                      },
                      child: const Text('Complete review'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Header checks
      expect(find.text('Search records'), findsOneWidget);
      expect(find.text('Find lost reports or found inventory'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      // Search input check
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Search item, email or location'), findsOneWidget);

      // Tab switcher checks
      expect(find.text('Lost Reports'), findsOneWidget);
      expect(find.text('Found Inventory'), findsOneWidget);

      // Cards list check (found items default)
      expect(find.text('Scientific calculator'), findsOneWidget);
      expect(find.text('Laptop charger'), findsOneWidget);
      expect(find.text('Black USB-C charger'), findsOneWidget);

      // Subtitle line formatting check matching mockup:
      // "Nicolas · ML · Sep 9"
      expect(find.text('Nicolas · ML · Sep 9'), findsOneWidget);
      expect(find.text('Andrea · Library · Sep 10'), findsOneWidget);
      expect(find.text('Library · Sep 11'), findsOneWidget);

      // Bottom Navigation Bar check
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('Register'), findsOneWidget);
      expect(find.text('Claims'), findsOneWidget);

      // Switch tab to Lost Reports
      await tester.tap(find.text('Lost Reports'));
      await tester.pumpAndSettle();

      expect(find.text('Brown leather wallet'), findsOneWidget);
      expect(find.text('Car keys'), findsOneWidget);
      expect(find.text('Scientific calculator'), findsNothing);

      // Search field filtering
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'wallet');
      await tester.pumpAndSettle();

      expect(find.text('Brown leather wallet'), findsOneWidget);
      expect(find.text('Car keys'), findsNothing);

      expect(find.text('Claim Available'), findsNWidgets(1));
      // Tap card to open A06 and refresh after a successful review.
      await tester.tap(find.text('Brown leather wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Review lost-1'), findsOneWidget);
      await tester.tap(find.text('Complete review'));
      await tester.pumpAndSettle();
      expect(find.text('Brown leather wallet'), findsNothing);
      expect(viewModel.searchQuery, 'wallet');
      expect(viewModel.selectedTab, AdminRecordType.lostReport);
    });
  });
}

class _AdminAuth extends AuthService {
  @override
  String? get currentUserId => 'admin-1';

  @override
  Future<String?> verifyAdminRole() async => null;
}

class _OnlineConnectivity implements ConnectivityService {
  @override
  Future<bool> isOnline() async => true;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

class _FakeLocalStorage extends AdminRecordsLocalStorage {
  List<AdminRecordItem> savedList = [];

  @override
  Future<List<AdminRecordItem>> loadRecords() async => List.of(savedList);

  @override
  Future<void> saveRecords(List<AdminRecordItem> records) async {
    savedList = List.of(records);
  }

  @override
  Future<void> clear() async {
    savedList.clear();
  }
}

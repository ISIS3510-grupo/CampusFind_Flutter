import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/features/auth/data/auth_service.dart';
import 'package:campusfind_flutter/features/found_inventory/data/firestore_found_inventory_repository.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_cache.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_runtime.dart';
import 'package:campusfind_flutter/features/found_inventory/presentation/found_inventory_detail_screen.dart';
import 'package:campusfind_flutter/features/found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/firestore_fakes.dart';
import '../../support/test_fonts.dart';

class _AdminAuth extends AuthService {
  _AdminAuth({this.roleError});

  String? uid = 'admin-1';
  String? roleError;

  @override
  String? get currentUserId => uid;

  @override
  Future<String?> verifyAdminRole() async => roleError;
}

class _Connectivity implements ConnectivityService {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(FoundInventoryRuntime.clear);

  testWidgets(
    'reopening detail uses cached public item and reloads private detail',
    (tester) async {
      final firestore = FakeFirestore(
        documents: {
          'foundItems/one': foundItemData(),
          'foundItemPrivate/one': {
            'privateCharacteristics': 'Scratch near screen',
          },
        },
      );
      final repository = FirestoreFoundInventoryRepository(
        firestore: firestore,
        cache: FoundInventoryCache(),
      );
      final auth = _AdminAuth();
      final connectivity = _Connectivity();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FoundInventoryDetailScreen(
                      itemId: 'one',
                      viewModel: FoundInventoryDetailViewModel(
                        repository: repository,
                        authService: auth,
                        connectivity: connectivity,
                      ),
                    ),
                  ),
                ),
                child: const Text('Open item'),
              ),
            ),
          ),
        ),
      );

      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Open item'));
        await tester.pumpAndSettle();
        expect(find.text('Black Calculator'), findsOneWidget);
        expect(find.text('Scratch near screen'), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItems/one')
            .length,
        1,
      );
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItemPrivate/one')
            .length,
        2,
      );
    },
  );

  testWidgets('refresh button retrieves updated Firestore data', (
    tester,
  ) async {
    final firestore = FakeFirestore(
      documents: {'foundItems/one': foundItemData()},
    );
    final repository = FirestoreFoundInventoryRepository(
      firestore: firestore,
      cache: FoundInventoryCache(),
    );
    final model = FoundInventoryDetailViewModel(
      repository: repository,
      authService: _AdminAuth(),
      connectivity: _Connectivity(),
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: FoundInventoryDetailScreen(itemId: 'one', viewModel: model),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Black Calculator'), findsOneWidget);

    firestore.documents['foundItems/one']!['title'] = 'Updated calculator';
    await tester.tap(find.byTooltip('Refresh item'));
    await tester.pumpAndSettle();
    expect(find.text('Updated calculator'), findsOneWidget);
    expect(
      firestore.documentReads.where((path) => path == 'foundItems/one').length,
      2,
    );
  });

  test(
    'offline shows valid public cache, hides private detail and blocks actions',
    () async {
      final firestore = FakeFirestore(
        documents: {
          'foundItems/one': foundItemData(),
          'foundItemPrivate/one': {'privateCharacteristics': 'Secret'},
        },
      );
      final repository = FirestoreFoundInventoryRepository(
        firestore: firestore,
        cache: FoundInventoryCache(),
      );
      final auth = _AdminAuth();
      final connectivity = _Connectivity();
      final model = FoundInventoryDetailViewModel(
        repository: repository,
        authService: auth,
        connectivity: connectivity,
      );
      addTearDown(model.dispose);
      await model.load('one');
      expect(model.privateOwnershipDetail, 'Secret');
      connectivity.online = false;
      expect(await model.checkOnlineBeforeAction(), isFalse);
      expect(model.canUseOnlineActions, isFalse);
      expect(model.privateOwnershipDetail, isNull);
      await model.load('one');
      expect(model.item?.title, 'Black Calculator');
      expect(model.privateOwnershipDetail, isNull);
      expect(model.canUseOnlineActions, isFalse);
      expect(
        firestore.documentReads
            .where((path) => path == 'foundItems/one')
            .length,
        1,
      );
    },
  );

  test('non-admin is denied before an item read', () async {
    final firestore = FakeFirestore(
      documents: {'foundItems/one': foundItemData()},
    );
    final model = FoundInventoryDetailViewModel(
      repository: FirestoreFoundInventoryRepository(
        firestore: firestore,
        cache: FoundInventoryCache(),
      ),
      authService: _AdminAuth(roleError: 'Denied'),
      connectivity: _Connectivity(),
    );
    addTearDown(model.dispose);
    await model.load('one');
    expect(model.accessDenied, isTrue);
    expect(model.item, isNull);
    expect(firestore.documentReads, isEmpty);
  });
}

import 'package:cloud_functions/cloud_functions.dart';
import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/features/admin/domain/walk_in_delivery_repository.dart';
import 'package:campusfind_flutter/features/admin/presentation/admin_walk_in_screen.dart';
import 'package:campusfind_flutter/features/admin/viewmodel/admin_walk_in_view_model.dart';
import 'package:campusfind_flutter/features/auth/data/auth_service.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_runtime.dart';
import 'package:campusfind_flutter/features/found_inventory/domain/found_inventory_item.dart';
import 'package:campusfind_flutter/features/found_inventory/domain/found_inventory_repository.dart';
import 'package:campusfind_flutter/features/found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends AuthService {
  _Auth({this.denied = false});
  final bool denied;
  @override
  String? get currentUserId => 'admin';
  @override
  Future<String?> verifyAdminRole() async => denied ? 'Denied' : null;
}

class _Network implements ConnectivityService {
  bool online = true;
  @override
  Future<bool> isOnline() async => online;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

class _Inventory implements FoundInventoryRepository {
  static const item = FoundInventoryItem(
    id: 'item',
    title: 'Black USB-C charger',
    status: 'available',
    locationName: 'Library · 3rd floor',
    foundAt: null,
    category: 'electronics',
  );
  @override
  Future<FoundInventoryItem?> getById(
    String id, {
    bool refresh = false,
  }) async => item;
  @override
  Future<List<FoundInventoryItem>> listItems() async => [item];
  @override
  Future<String?> getPrivateOwnershipDetail(String id) async =>
      'White sticker near the cable';
  @override
  FoundInventoryItem? getCached(String id) => item;
  @override
  void invalidate(String id) {}
  @override
  void clear() {}
}

class _Delivery implements WalkInDeliveryRepository {
  int calls = 0;
  String? email;
  @override
  Future<void> deliver({
    required String foundItemId,
    required String studentEmail,
  }) async {
    calls++;
    email = studentEmail;
  }
}

class _MissingCallable extends FirebaseFunctionsException {
  _MissingCallable() : super(code: 'not-found', message: 'Function not found');
}

class _FailingDelivery extends _Delivery {
  @override
  Future<void> deliver({
    required String foundItemId,
    required String studentEmail,
  }) async => throw _MissingCallable();
}

AdminWalkInViewModel _model(
  _Delivery delivery,
  _Network network, {
  bool denied = false,
}) => AdminWalkInViewModel(
  inventory: FoundInventoryDetailViewModel(
    repository: _Inventory(),
    authService: _Auth(denied: denied),
    connectivity: network,
  ),
  repository: delivery,
  disposeInventory: true,
);

void main() {
  tearDown(FoundInventoryRuntime.clear);

  test('walk-in delivery maps the callable error to a user message', () async {
    final model = _model(_FailingDelivery(), _Network());
    addTearDown(model.dispose);
    await model.load('item');
    model.setEmail('student@uniandes.edu.co');
    model.setIdentityChecked(true);
    expect(await model.deliver('item'), false);
    expect(
      model.error,
      'No student account or item was found for this delivery.',
    );
  });

  test('changing the student email clears the identity check', () async {
    final model = _model(_Delivery(), _Network());
    addTearDown(model.dispose);
    model.setEmail('student@uniandes.edu.co');
    model.setIdentityChecked(true);
    model.setEmail(' STUDENT@uniandes.edu.co ');
    expect(model.identityChecked, true);
    model.setEmail('other@uniandes.edu.co');
    expect(model.identityChecked, false);
  });

  test(
    'walk-in validates email and physical ID, then invalidates A05',
    () async {
      final delivery = _Delivery();
      final model = _model(delivery, _Network());
      addTearDown(model.dispose);
      FoundInventoryRuntime.cache.put(_Inventory.item);
      await model.load('item');
      model.setEmail('wrong@example.com');
      model.setIdentityChecked(true);
      expect(await model.deliver('item'), false);
      expect(model.error, 'Enter a valid Uniandes email.');
      model.setEmail(' STUDENT@UNIANDES.EDU.CO ');
      model.setIdentityChecked(false);
      expect(model.canDeliver, false);
      model.setIdentityChecked(true);
      expect(await model.deliver('item'), true);
      expect(delivery.calls, 1);
      expect(delivery.email, 'student@uniandes.edu.co');
      expect(FoundInventoryRuntime.cache.get('item'), isNull);
      expect(await model.deliver('item'), false);
      expect(delivery.calls, 1);
    },
  );

  test('offline and unauthorized administrators cannot deliver', () async {
    final network = _Network();
    final delivery = _Delivery();
    final model = _model(delivery, network);
    addTearDown(model.dispose);
    await model.load('item');
    model.setEmail('student@uniandes.edu.co');
    model.setIdentityChecked(true);
    network.online = false;
    expect(await model.deliver('item'), false);
    expect(delivery.calls, 0);

    final denied = _model(_Delivery(), _Network(), denied: true);
    addTearDown(denied.dispose);
    await denied.load('item');
    expect(denied.inventory.accessDenied, true);
    expect(denied.canDeliver, false);
  });

  testWidgets('A09 displays real item data and keeps delivery gated', (
    tester,
  ) async {
    final delivery = _Delivery();
    final model = _model(delivery, _Network());
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      AdminWalkInScreen(foundItemId: 'item', viewModel: model),
                ),
              ),
              child: const Text('Admin home'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Admin home'));
    await tester.pumpAndSettle();
    expect(find.text('Item details'), findsOneWidget);
    expect(find.text('Black USB-C charger'), findsOneWidget);
    expect(find.text('Category: Electronics'), findsOneWidget);
    expect(find.text('White sticker near the cable'), findsOneWidget);
    expect(model.canDeliver, false);
    await tester.enterText(find.byType(TextField), 'student@uniandes.edu.co');
    expect(find.textContaining('I verified the student'), findsNothing);
    await tester.ensureVisible(find.text('Physical identity verification'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Physical identity verification'));
    await tester.pumpAndSettle();
    expect(model.canDeliver, true);
    await tester.tap(find.text('Create report & mark as delivered'));
    await tester.pumpAndSettle();
    expect(delivery.calls, 1);
    expect(find.text('Walk-in delivery recorded'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Admin home'), findsOneWidget);
    expect(find.text('Item details'), findsNothing);
  });
}

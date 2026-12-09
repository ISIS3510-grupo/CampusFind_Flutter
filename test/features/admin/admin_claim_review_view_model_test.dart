import 'package:cloud_functions/cloud_functions.dart';
import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/features/admin/domain/claim_review_case.dart';
import 'package:campusfind_flutter/features/admin/domain/ownership_comparison.dart';
import 'package:campusfind_flutter/features/admin/presentation/admin_claim_review_screen.dart';
import 'package:campusfind_flutter/features/admin/viewmodel/admin_claim_review_view_model.dart';
import 'package:campusfind_flutter/features/auth/data/auth_service.dart';
import 'package:campusfind_flutter/features/found_inventory/data/found_inventory_runtime.dart';
import 'package:campusfind_flutter/features/found_inventory/domain/found_inventory_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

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

class _Repository implements AdminClaimReviewRepository {
  final cases = [
    const ClaimReviewCase(
      claimId: 'claim-1',
      reportId: 'report',
      foundItemId: 'item',
      claimantUid: 'student',
      status: 'pending',
      reportTitle: 'Lost calculator',
      foundItemTitle: 'Found calculator',
      claimantName: 'Student',
      claimantEmail: 'student@uniandes.edu.co',
      ownershipAnswer: 'Scratch near screen',
      foundPrivateDetail: 'Scratch near screen',
      reportPrivateDetail: null,
    ),
    const ClaimReviewCase(
      claimId: 'claim-2',
      reportId: 'report',
      foundItemId: 'item',
      claimantUid: 'student',
      status: 'pending',
      reportTitle: 'Lost calculator',
      foundItemTitle: 'Found calculator',
      claimantName: 'Student',
      claimantEmail: 'student@uniandes.edu.co',
      ownershipAnswer: 'Other detail',
      foundPrivateDetail: 'Scratch near screen',
      reportPrivateDetail: null,
    ),
  ];
  int reviews = 0;
  int deliveries = 0;

  @override
  Future<List<ClaimReviewCase>> loadClaims({
    String? reportId,
    String? foundItemId,
  }) async => cases;
  @override
  Future<bool> reviewClaim(
    ClaimReviewCase claim, {
    required bool approve,
  }) async {
    reviews++;
    return true;
  }

  @override
  Future<bool> deliverClaim(ClaimReviewCase claim) async {
    deliveries++;
    return true;
  }

  @override
  Future<bool> closeReport({
    required String reportId,
    required String foundItemId,
  }) async => true;
}

class _MissingCallable extends FirebaseFunctionsException {
  _MissingCallable() : super(code: 'not-found', message: 'Function not found');
}

class _FailingRepository extends _Repository {
  @override
  Future<bool> deliverClaim(ClaimReviewCase claim) async =>
      throw _MissingCallable();
}

class _MissingPrivateRepository extends _Repository {
  @override
  Future<List<ClaimReviewCase>> loadClaims({
    String? reportId,
    String? foundItemId,
  }) async => [
    const ClaimReviewCase(
      claimId: 'claim-1',
      reportId: 'report',
      foundItemId: 'item',
      claimantUid: 'student',
      status: 'pending',
      reportTitle: 'Lost calculator',
      foundItemTitle: 'Found calculator',
      claimantName: 'Student',
      claimantEmail: 'student@uniandes.edu.co',
      ownershipAnswer: 'Scratch near screen',
      foundPrivateDetail: null,
      reportPrivateDetail: null,
    ),
  ];
}

void main() {
  tearDown(FoundInventoryRuntime.clear);

  test('delivery shows a short message for callable errors', () async {
    final model = AdminClaimReviewViewModel(
      repository: _FailingRepository(),
      authService: _Auth(),
      connectivity: _Network(),
    );
    addTearDown(model.dispose);
    await model.load(reportId: 'report');
    model.setOwnershipChecked(true);
    model.setIdentityChecked(true);
    expect(await model.deliver(), false);
    expect(
      model.message,
      'Action could not be completed. Refresh and check current statuses.',
    );
  });

  test('advisory comparison mirrors shared ownership thresholds', () {
    expect(
      compareOwnership(
        'Casio scratch screen',
        'Casio scratch near screen',
      ).verdict,
      'LIKELY_MATCH',
    );
    expect(
      compareOwnership('Casio scratch screen', 'Casio').verdict,
      'PARTIAL_MATCH',
    );
    expect(
      compareOwnership('Casio scratch screen', 'different answer').verdict,
      'NO_MATCH',
    );
    expect(
      compareOwnership('Cálculo único', 'calculo unico').verdict,
      'LIKELY_MATCH',
    );
  });

  test('selecting among claims resets evidence confirmations', () async {
    final model = AdminClaimReviewViewModel(
      repository: _Repository(),
      authService: _Auth(),
      connectivity: _Network(),
    );
    addTearDown(model.dispose);
    await model.load(reportId: 'report');
    expect(model.claims.length, 2);
    model.setOwnershipChecked(true);
    model.setIdentityChecked(true);
    model.selectClaim('claim-2');
    expect(model.selectedClaimId, 'claim-2');
    expect(model.ownershipChecked, false);
    expect(model.identityChecked, false);
  });

  test('delivery requires both checks and invalidates A05 cache', () async {
    final repository = _Repository();
    final network = _Network();
    final model = AdminClaimReviewViewModel(
      repository: repository,
      authService: _Auth(),
      connectivity: network,
    );
    addTearDown(model.dispose);
    FoundInventoryRuntime.cache.put(
      const FoundInventoryItem(
        id: 'item',
        title: 'Found calculator',
        status: 'available',
        locationName: 'Campus',
        foundAt: null,
        photoPath: null,
      ),
    );
    await model.load(reportId: 'report');
    expect(await model.deliver(), false);
    model.setOwnershipChecked(true);
    expect(await model.deliver(), false);
    model.setIdentityChecked(true);
    expect(await model.deliver(), true);
    expect(repository.deliveries, 1);
    expect(model.changed, true);
    expect(FoundInventoryRuntime.cache.get('item'), isNull);
  });

  test(
    'offline clears private claims and blocks review and delivery',
    () async {
      final repository = _Repository();
      final network = _Network();
      final model = AdminClaimReviewViewModel(
        repository: repository,
        authService: _Auth(),
        connectivity: network,
      );
      addTearDown(model.dispose);
      await model.load(reportId: 'report');
      model.setOwnershipChecked(true);
      model.setIdentityChecked(true);
      network.online = false;
      expect(await model.deliver(), false);
      expect(model.isOffline, true);
      expect(model.claims, isEmpty);
      expect(repository.deliveries, 0);
      expect(await model.review(approve: true), false);
      network.online = true;
      await model.load(reportId: 'report');
      expect(model.claims.length, 2);
    },
  );

  test('non-admin cannot retrieve private claim information', () async {
    final model = AdminClaimReviewViewModel(
      repository: _Repository(),
      authService: _Auth(denied: true),
      connectivity: _Network(),
    );
    addTearDown(model.dispose);
    await model.load(reportId: 'report');
    expect(model.accessDenied, true);
    expect(model.claims, isEmpty);
  });

  testWidgets('A06 shows claim details and gates physical delivery', (
    tester,
  ) async {
    final repository = _Repository();
    final model = AdminClaimReviewViewModel(
      repository: repository,
      authService: _Auth(),
      connectivity: _Network(),
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AdminClaimReviewScreen(
                    reportId: 'report',
                    viewModel: model,
                  ),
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
    expect(find.text('Claim review'), findsOneWidget);
    expect(find.textContaining('Found: Found calculator'), findsOneWidget);
    expect(find.textContaining('Scratch near screen'), findsWidgets);
    expect(model.canDeliver, false);
    await tester.ensureVisible(
      find.text(
        'I compared the private ownership details and verified ownership.',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(
        'I compared the private ownership details and verified ownership.',
      ),
    );
    await tester.pumpAndSettle();
    expect(model.ownershipChecked, true);
    expect(model.canDeliver, false);
    await tester.ensureVisible(
      find.text(
        'I physically verified the Uniandes ID and confirmed it matches the claimant and institutional email.',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(
        'I physically verified the Uniandes ID and confirmed it matches the claimant and institutional email.',
      ),
    );
    await tester.pumpAndSettle();
    expect(model.identityChecked, true);
    expect(model.canDeliver, true);
    await tester.ensureVisible(find.text('Verify ID & mark as delivered'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify ID & mark as delivered'));
    await tester.pumpAndSettle();
    expect(repository.deliveries, 1);
    expect(find.text('Delivery recorded'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Admin home'), findsOneWidget);
    expect(find.text('Claim review'), findsNothing);
  });

  testWidgets('A06 does not call missing private evidence a mismatch', (
    tester,
  ) async {
    final model = AdminClaimReviewViewModel(
      repository: _MissingPrivateRepository(),
      authService: _Auth(),
      connectivity: _Network(),
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminClaimReviewScreen(reportId: 'report', viewModel: model),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Cannot compare: private item detail not recorded'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Private item detail does not match'),
      findsNothing,
    );
    expect(
      find.textContaining('verified ownership using other evidence'),
      findsOneWidget,
    );
  });
}

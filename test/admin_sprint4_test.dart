import 'dart:async';

import 'package:campusfind_flutter/core/network/connectivity_service.dart';
import 'package:campusfind_flutter/features/admin/domain/admin_dashboard_repository.dart';
import 'package:campusfind_flutter/features/admin/domain/found_item_registration_repository.dart';
import 'package:campusfind_flutter/features/admin/domain/admin_dashboard_data.dart';
import 'package:campusfind_flutter/features/admin/domain/found_item_draft.dart';
import 'package:campusfind_flutter/features/admin/domain/office_activity.dart';
import 'package:campusfind_flutter/features/admin/viewmodel/admin_dashboard_view_model.dart';
import 'package:campusfind_flutter/features/admin/viewmodel/register_found_item_view_model.dart';
import 'package:campusfind_flutter/features/auth/data/auth_service.dart';
import 'package:campusfind_flutter/features/reports/data/photo_picker.dart';
import 'package:campusfind_flutter/models/campus_locations.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeConnectivity implements ConnectivityService {
  FakeConnectivity(this.online);

  bool online;
  final controller = StreamController<bool>.broadcast();

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onlineChanges => controller.stream;

  void change(bool value) {
    online = value;
    controller.add(value);
  }
}

class FakeRegistrations implements FoundItemRegistrationRepository {
  FakeRegistrations(this.connectivity);

  final FakeConnectivity connectivity;
  final sent = <FoundItemDraft>[];
  final queue = <FoundItemDraft>[];
  var _next = 0;

  @override
  String newId() => 'item${_next++}';

  @override
  Future<RegistrationResult> register(FoundItemDraft draft) async {
    if (!connectivity.online) {
      queue.add(draft);
      return RegistrationResult.queued;
    }
    sent.add(draft);
    return RegistrationResult.sent;
  }

  @override
  Future<int> syncPending() async {
    final count = queue.length;
    sent.addAll(queue);
    queue.clear();
    return count;
  }

  @override
  Future<int> pendingCount() async => queue.length;
}

class FakeAuth extends AuthService {
  const FakeAuth();

  @override
  String? get currentUserId => 'admin1';
}

class NoPhotos implements PhotoPicker {
  @override
  Future<String?> pickFromGallery() async => null;

  @override
  Future<String?> takePhoto() async => null;
}

class FakeDashboardRepository implements AdminDashboardRepository {
  int calls = 0;

  @override
  Future<AdminDashboardData> fetch() async {
    calls++;
    return AdminDashboardData(
      newFoundToday: 3,
      pendingClaims: 2,
      matchesToday: 4,
      activity: computeOfficeActivity(
        OfficeActivityInput(
          foundMillis: [DateTime.utc(2026, 11, 23, 14).millisecondsSinceEpoch],
          claimMillis: const [],
          days: 60,
        ),
      ),
      updatedAt: DateTime(2026, 11, 27, 20),
    );
  }
}

class MemorySnapshots implements AdminDashboardSnapshotStore {
  final values = <String, AdminDashboardData>{};

  @override
  Future<AdminDashboardData?> read(String adminUid) async => values[adminUid];

  @override
  Future<void> write(String adminUid, AdminDashboardData data) async {
    values[adminUid] = data;
  }
}

void main() {
  group('Sprint 4 BQ: office activity by weekday and time block', () {
    test('groups found items and claims by weekday and block', () {
      // 23 Nov 2026 is a Monday. Instants are UTC; Bogotá is UTC-5.
      final activity = computeOfficeActivity(
        OfficeActivityInput(
          foundMillis: [
            DateTime.utc(2026, 11, 23, 14, 30).millisecondsSinceEpoch,
            DateTime.utc(2026, 11, 23, 13).millisecondsSinceEpoch,
            DateTime.utc(2026, 11, 25, 19).millisecondsSinceEpoch,
          ],
          claimMillis: [
            DateTime.utc(2026, 11, 23, 14).millisecondsSinceEpoch,
            DateTime.utc(2026, 11, 30, 2).millisecondsSinceEpoch,
          ],
          days: 60,
        ),
      );

      expect(activity.totalFound, 3);
      expect(activity.totalClaims, 2);
      expect(activity.foundBySlot[0][OfficeBlock.morning.index], 2);
      expect(activity.foundBySlot[2][OfficeBlock.afternoon.index], 1);
      expect(activity.claimsBySlot[6][OfficeBlock.outside.index], 1);
      expect(activity.busiestSlot, (0, OfficeBlock.morning));
      expect(activity.foundByWeekday(), [2, 0, 1, 0, 0, 0, 0]);
    });

    test('survives a JSON round trip for the SQLite snapshot', () {
      final activity = computeOfficeActivity(
        OfficeActivityInput(
          foundMillis: [DateTime.utc(2026, 11, 24, 16).millisecondsSinceEpoch],
          claimMillis: const [],
          days: 30,
        ),
      );
      final copy = OfficeActivity.fromJson(activity.toJson());
      expect(copy.foundBySlot, activity.foundBySlot);
      expect(copy.days, 30);
    });

    test('uses Bogotá time whatever the device time zone is', () {
      // 22:00 UTC on Monday is 17:00 in Bogotá: Monday, 16-19 block.
      final activity = computeOfficeActivity(
        OfficeActivityInput(
          foundMillis: [DateTime.utc(2026, 11, 23, 22).millisecondsSinceEpoch],
          claimMillis: const [],
          days: 60,
        ),
      );
      expect(activity.foundBySlot[0][OfficeBlock.evening.index], 1);
    });

    test('a damaged snapshot becomes an empty activity', () {
      final activity = OfficeActivity.fromJson({
        'found': [
          [1],
        ],
        'days': 60,
      });
      expect(activity.isEmpty, isTrue);
    });

    test('blocks follow the office hours', () {
      expect(OfficeBlock.of(6), OfficeBlock.outside);
      expect(OfficeBlock.of(7), OfficeBlock.morning);
      expect(OfficeBlock.of(12), OfficeBlock.midday);
      expect(OfficeBlock.of(18), OfficeBlock.evening);
      expect(OfficeBlock.of(19), OfficeBlock.outside);
    });
  });

  group('A02 register found item', () {
    RegisterFoundItemViewModel build(
      FakeConnectivity net,
      FakeRegistrations repo,
    ) => RegisterFoundItemViewModel(
      repository: repo,
      connectivity: net,
      photoPicker: NoPhotos(),
      loadLocations: () async => defaultUniandesLocations,
      authService: const FakeAuth(),
    );

    test('validates the required fields', () async {
      final net = FakeConnectivity(true);
      final vm = build(net, FakeRegistrations(net));
      expect(vm.validate(title: 'ab'), isNotNull);
      expect(vm.validate(title: 'Calculator'), 'Choose a category.');
      vm.selectCategory('electronics');
      expect(vm.validate(title: 'Calculator'), isNotNull);
      vm.selectLocation(defaultUniandesLocations.first.name);
      expect(vm.validate(title: 'Calculator'), isNull);
    });

    test(
      'sends online and queues offline, then syncs on reconnection',
      () async {
        final net = FakeConnectivity(true);
        final repo = FakeRegistrations(net);
        final vm = build(net, repo);
        await vm.start();

        vm
          ..selectCategory('electronics')
          ..selectLocation(defaultUniandesLocations.first.name);
        expect(
          await vm.submit(
            title: 'Calculator',
            description: 'Calculator',
            privateCharacteristics: 'Name on the back',
          ),
          RegisterStatus.sent,
        );
        expect(repo.sent.single.reporterUid, 'admin1');
        expect(repo.sent.single.privateCharacteristics, 'Name on the back');

        net.online = false;
        vm
          ..selectCategory('keys')
          ..selectLocation(defaultUniandesLocations.first.name);
        expect(
          await vm.submit(
            title: 'Keys',
            description: 'Keys',
            privateCharacteristics: '',
          ),
          RegisterStatus.queued,
        );
        expect(vm.pending, 1);

        net.change(true);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(repo.sent, hasLength(2));
        expect(vm.pending, 0);
        vm.dispose();
      },
    );
  });

  group('A01 admin dashboard', () {
    test('stores the dashboard and shows it offline', () async {
      final net = FakeConnectivity(true);
      final snapshots = MemorySnapshots();
      final repository = FakeDashboardRepository();
      final online = AdminDashboardViewModel(
        repository: repository,
        snapshots: snapshots,
        registrations: FakeRegistrations(net),
        connectivity: net,
        authService: const FakeAuth(),
      );
      await online.start();
      expect(online.data!.newFoundToday, 3);
      expect(snapshots.values['admin1'], isNotNull);
      online.dispose();

      net.online = false;
      final offline = AdminDashboardViewModel(
        repository: repository,
        snapshots: snapshots,
        registrations: FakeRegistrations(net),
        connectivity: net,
        authService: const FakeAuth(),
      );
      await offline.start();
      expect(offline.isOffline, isTrue);
      expect(offline.showingStoredData, isTrue);
      expect(offline.data!.pendingClaims, 2);
      expect(repository.calls, 1);

      net.change(true);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, 2);
      expect(offline.showingStoredData, isFalse);
      offline.dispose();
    });
  });
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/connectivity_service.dart';
import '../../auth/data/auth_service.dart';
import '../data/admin_dashboard_repository.dart';
import '../data/found_item_registration_repository.dart';
import '../domain/admin_dashboard_data.dart';

// Admin dashboard (A01). Shows the last stored snapshot right away, then
// refreshes it from Firestore. Without connection it keeps the snapshot and
// refreshes by itself when the connection comes back, after sending the found
// items that were registered offline.
class AdminDashboardViewModel extends ChangeNotifier {
  AdminDashboardViewModel({
    AdminDashboardRepository? repository,
    AdminDashboardSnapshotStore? snapshots,
    FoundItemRegistrationRepository? registrations,
    ConnectivityService? connectivity,
    AuthService authService = const AuthService(),
  }) : _repository = repository ?? FirestoreAdminDashboardRepository(),
       _snapshots = snapshots ?? SqfliteAdminDashboardSnapshotStore(),
       _registrations =
           registrations ?? FirestoreFoundItemRegistrationRepository(),
       _connectivity = connectivity ?? DeviceConnectivityService(),
       _authService = authService;

  final AdminDashboardRepository _repository;
  final AdminDashboardSnapshotStore _snapshots;
  final FoundItemRegistrationRepository _registrations;
  final ConnectivityService _connectivity;
  final AuthService _authService;

  StreamSubscription<bool>? _connectionSubscription;
  bool _disposed = false;

  AdminDashboardData? _data;
  AdminDashboardData? get data => _data;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isOffline = false;
  bool get isOffline => _isOffline;

  bool _showingStoredData = false;
  // True when the numbers come from the SQLite snapshot, not from Firestore.
  bool get showingStoredData => _showingStoredData;

  int _pendingSync = 0;
  int get pendingSync => _pendingSync;

  String? _message;
  String? get message => _message;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  Future<void> start() async {
    _connectionSubscription ??= _connectivity.onlineChanges.listen(
      _onConnectionChanged,
    );
    await load();
  }

  Future<void> load() async {
    if (_isLoading) return;
    _isLoading = true;
    _errorMessage = null;
    _notify();

    final uid = _authService.currentUserId;
    if (_data == null && uid != null) {
      final stored = await _safe(() => _snapshots.read(uid));
      if (stored != null) {
        _data = stored;
        _showingStoredData = true;
        _notify();
      }
    }
    _pendingSync = await _safe(_registrations.pendingCount) ?? _pendingSync;

    _isOffline = !await _connectivity.isOnline();
    if (_isOffline) {
      _isLoading = false;
      if (_data == null) {
        _errorMessage =
            'No connection and no saved dashboard yet. It will load when the '
            'connection comes back.';
      }
      _notify();
      return;
    }

    try {
      final fresh = await _repository.fetch().timeout(
        const Duration(seconds: 15),
      );
      _data = fresh;
      _showingStoredData = false;
      if (uid != null) await _safe(() => _snapshots.write(uid, fresh));
    } catch (_) {
      _errorMessage = _data == null
          ? 'The dashboard could not be loaded. Pull down to try again.'
          : 'Could not refresh. Showing the last saved data.';
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  Future<void> refreshPending() async {
    _pendingSync = await _safe(_registrations.pendingCount) ?? _pendingSync;
    _notify();
  }

  void clearMessage() {
    _message = null;
  }

  Future<void> _onConnectionChanged(bool online) async {
    if (!online) {
      _isOffline = true;
      _notify();
      return;
    }
    final wasOffline = _isOffline;
    _isOffline = false;
    final sent = await _safe(_registrations.syncPending) ?? 0;
    if (wasOffline || sent > 0) {
      _message = sent > 0
          ? 'Connection restored. $sent found item${sent == 1 ? '' : 's'} sent.'
          : 'Connection restored. Dashboard updated.';
    }
    await load();
  }

  Future<T?> _safe<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (_) {
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _connectionSubscription?.cancel();
    super.dispose();
  }
}

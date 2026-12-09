import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/connectivity_service.dart';
import '../../auth/data/auth_service.dart';
import '../data/found_inventory_runtime.dart';
import '../domain/found_inventory_item.dart';
import '../domain/found_inventory_repository.dart';

class FoundInventoryDetailViewModel extends ChangeNotifier {
  FoundInventoryDetailViewModel({
    required this.repository,
    AuthService? authService,
    ConnectivityService? connectivity,
  }) : authService = authService ?? const AuthService(),
       connectivity = connectivity ?? DeviceConnectivityService();

  final FoundInventoryRepository repository;
  final AuthService authService;
  final ConnectivityService connectivity;

  FoundInventoryItem? item;
  String? privateOwnershipDetail;
  String? message;
  String? privateMessage;
  bool isLoading = false;
  bool isOffline = false;
  bool accessDenied = false;
  int _generation = 0;

  bool get canUseOnlineActions =>
      item != null && !isOffline && !isLoading && !accessDenied;

  Future<void> load(String id, {bool refresh = false}) async {
    final generation = ++_generation;
    final uid = authService.currentUserId;
    isLoading = true;
    item = null;
    accessDenied = false;
    message = null;
    privateMessage = null;
    privateOwnershipDetail = null;
    notifyListeners();

    if (uid == null) {
      _deny();
      return;
    }

    try {
      isOffline = !await connectivity.isOnline();
      if (!_current(generation, uid)) return;

      if (isOffline) {
        if (!FoundInventoryRuntime.isVerified(uid)) {
          _deny();
          return;
        }
        item = repository.getCached(id);
        message = item == null
            ? 'No connection. This item is not available in memory. Retry when online.'
            : 'Offline: showing a recently cached item. Retry when online.';
        privateMessage = 'Private detail is unavailable offline.';
        isLoading = false;
        notifyListeners();
        return;
      }

      final roleError = await authService.verifyAdminRole();
      if (!_current(generation, uid)) return;
      if (roleError != null) {
        FoundInventoryRuntime.clear();
        _deny();
        return;
      }
      FoundInventoryRuntime.markVerified(uid);

      // Await into locals: a stale load must not overwrite the current state.
      final loaded = await repository.getById(id, refresh: refresh);
      if (!_current(generation, uid)) return;
      item = loaded;
      if (item == null) {
        message = 'This found item could not be found.';
      } else {
        try {
          final detail = await repository.getPrivateOwnershipDetail(id);
          if (!_current(generation, uid)) return;
          privateOwnershipDetail = detail;
          if (privateOwnershipDetail == null ||
              privateOwnershipDetail!.trim().isEmpty) {
            privateMessage = 'No private detail recorded.';
          }
        } catch (error) {
          if (!_current(generation, uid)) return;
          if (error is FirebaseException &&
              (error.code == 'unavailable' ||
                  error.code == 'deadline-exceeded')) {
            isOffline = true;
            message = 'Connection unavailable. Showing a recently cached item.';
            privateMessage = 'Private detail is unavailable offline.';
          } else {
            privateMessage = 'Private detail could not be loaded.';
          }
        }
      }
    } catch (_) {
      if (!_current(generation, uid)) return;
      // A valid cache entry can still be shown if Firestore becomes unreachable.
      item = FoundInventoryRuntime.isVerified(uid)
          ? repository.getCached(id)
          : null;
      isOffline = true;
      message = item == null
          ? 'Unable to load this item. Check your connection and retry.'
          : 'Connection unavailable. Showing a recently cached item.';
      privateMessage = 'Private detail is unavailable offline.';
    }
    isLoading = false;
    notifyListeners();
  }

  Future<void> refresh(String id) => load(id, refresh: true);

  Future<bool> checkOnlineBeforeAction() async {
    try {
      if (await connectivity.isOnline()) return true;
    } catch (_) {}
    isOffline = true;
    message = 'Connection unavailable. Retry when online.';
    privateOwnershipDetail = null;
    privateMessage = 'Private detail is unavailable offline.';
    notifyListeners();
    return false;
  }

  void invalidate(String id) => repository.invalidate(id);

  bool _current(int generation, String uid) {
    if (generation != _generation) return false;
    if (authService.currentUserId != uid) {
      _deny();
      return false;
    }
    return true;
  }

  void _deny() {
    item = null;
    privateOwnershipDetail = null;
    privateMessage = null;
    message = 'Administrator access is required.';
    accessDenied = true;
    isLoading = false;
    notifyListeners();
  }
}

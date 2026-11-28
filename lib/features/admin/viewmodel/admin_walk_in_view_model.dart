import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../../found_inventory/data/found_inventory_runtime.dart';
import '../../found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import '../domain/walk_in_delivery_repository.dart';

class AdminWalkInViewModel extends ChangeNotifier {
  AdminWalkInViewModel({
    required this.inventory,
    required this.repository,
    this.disposeInventory = false,
  }) {
    inventory.addListener(_notify);
  }

  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  final FoundInventoryDetailViewModel inventory;
  final WalkInDeliveryRepository repository;
  final bool disposeInventory;

  String email = '';
  String? error;
  bool identityChecked = false;
  bool isBusy = false;
  bool changed = false;

  bool get emailValid => RegExp(
    r'^[^\s@]+@uniandes\.edu\.co$',
    caseSensitive: false,
  ).hasMatch(email.trim());

  bool get canDeliver =>
      !isBusy &&
      !changed &&
      inventory.canUseOnlineActions &&
      inventory.item?.status == 'available' &&
      identityChecked &&
      emailValid;

  Future<void> load(String foundItemId) => inventory.load(foundItemId);

  Future<void> refresh(String foundItemId) async {
    identityChecked = false;
    error = null;
    _notify();
    await inventory.refresh(foundItemId);
  }

  void setEmail(String value) {
    // A different student needs a new identity check; only case or spaces
    // do not change who it is.
    if (value.trim().toLowerCase() != email.trim().toLowerCase()) {
      identityChecked = false;
    }
    email = value;
    error = null;
    _notify();
  }

  void setIdentityChecked(bool value) {
    identityChecked = value;
    _notify();
  }

  Future<bool> deliver(String foundItemId) async {
    if (isBusy || changed) return false;
    if (!emailValid) {
      error = 'Enter a valid Uniandes email.';
      _notify();
      return false;
    }
    if (!canDeliver) {
      error = inventory.isOffline
          ? 'Reconnect before registering a delivery.'
          : 'Verify the physical ID before registering delivery.';
      _notify();
      return false;
    }
    isBusy = true;
    error = null;
    _notify();
    try {
      if (!await inventory.checkOnlineBeforeAction()) {
        error = 'Reconnect before registering a delivery.';
        return false;
      }
      if (await inventory.authService.verifyAdminRole() != null) {
        error = 'Administrator access is required.';
        return false;
      }
      await repository.deliver(
        foundItemId: foundItemId,
        studentEmail: email.trim().toLowerCase(),
      );
      FoundInventoryRuntime.cache.invalidate(foundItemId);
      changed = true;
      return true;
    } on FirebaseFunctionsException catch (exception) {
      debugPrint(
        'Admin walk-in delivery failed: ${exception.code} ${exception.message}',
      );
      error = switch (exception.code) {
        'permission-denied' => 'Administrator access is required.',
        'invalid-argument' => 'Enter a valid Uniandes email.',
        'not-found' =>
          'No student account or item was found for this delivery.',
        _ =>
          'Delivery could not be completed. Check the item status and retry.',
      };
      return false;
    } catch (exception) {
      debugPrint('Admin walk-in delivery failed: ${exception.runtimeType}');
      error = 'Delivery could not be completed. Retry after checking the item.';
      return false;
    } finally {
      // The cache was already invalidated if the delivery finished after the
      // screen closed; only the notification is skipped.
      isBusy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    inventory.removeListener(_notify);
    if (disposeInventory) inventory.dispose();
    super.dispose();
  }
}

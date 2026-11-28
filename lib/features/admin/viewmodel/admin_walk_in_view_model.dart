import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../../found_inventory/data/found_inventory_runtime.dart';
import '../../found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import '../data/firestore_walk_in_repository.dart';

class AdminWalkInViewModel extends ChangeNotifier {
  AdminWalkInViewModel({
    required this.inventory,
    required this.repository,
    this.disposeInventory = false,
  }) {
    inventory.addListener(notifyListeners);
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
    notifyListeners();
    await inventory.refresh(foundItemId);
  }

  void setEmail(String value) {
    email = value;
    error = null;
    notifyListeners();
  }

  void setIdentityChecked(bool value) {
    identityChecked = value;
    notifyListeners();
  }

  Future<bool> deliver(String foundItemId) async {
    if (isBusy || changed) return false;
    if (!emailValid) {
      error = 'Enter a valid Uniandes email.';
      notifyListeners();
      return false;
    }
    if (!canDeliver) {
      error = inventory.isOffline
          ? 'Reconnect before registering a delivery.'
          : 'Verify the physical ID before registering delivery.';
      notifyListeners();
      return false;
    }
    isBusy = true;
    error = null;
    notifyListeners();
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
      debugPrint('Admin walk-in delivery failed: ${exception.code}');
      error = switch (exception.code) {
        'permission-denied' => 'Administrator access is required.',
        'invalid-argument' => 'Enter a valid Uniandes email.',
        _ =>
          'Delivery service error (${exception.code}): '
              '${exception.message ?? 'Check the service and item status.'}',
      };
      return false;
    } catch (exception) {
      debugPrint('Admin walk-in delivery failed: ${exception.runtimeType}');
      error = 'Delivery could not be completed. Retry after checking the item.';
      return false;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    inventory.removeListener(notifyListeners);
    if (disposeInventory) inventory.dispose();
    super.dispose();
  }
}

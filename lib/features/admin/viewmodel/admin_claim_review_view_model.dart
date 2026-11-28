import 'package:flutter/foundation.dart';

import '../../../core/network/connectivity_service.dart';
import '../../auth/data/auth_service.dart';
import '../../found_inventory/data/found_inventory_runtime.dart';
import '../domain/claim_review_case.dart';

class AdminClaimReviewViewModel extends ChangeNotifier {
  AdminClaimReviewViewModel({
    required this.repository,
    AuthService? authService,
    ConnectivityService? connectivity,
  }) : authService = authService ?? const AuthService(),
       connectivity = connectivity ?? DeviceConnectivityService();

  final AdminClaimReviewRepository repository;
  final AuthService authService;
  final ConnectivityService connectivity;

  List<ClaimReviewCase> claims = const [];
  String? selectedClaimId;
  String? message;
  String? cachedItemTitle;
  WalkInEvidence? walkInEvidence;
  bool isLoading = false;
  bool isBusy = false;
  bool isOffline = false;
  bool accessDenied = false;
  bool ownershipChecked = false;
  bool identityChecked = false;
  bool changed = false;
  bool delivered = false;
  // Report and item of the delivery that finished (claim or walk-in). The
  // finalization closes exactly this pair, never the current selection.
  ({String reportId, String foundItemId})? deliveredTarget;
  int _generation = 0;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }

  void _markDelivered(String reportId, String foundItemId) {
    delivered = true;
    deliveredTarget = (reportId: reportId, foundItemId: foundItemId);
  }

  void _syncDeliveredWithSelection() {
    final claim = selectedClaim;
    delivered = claim?.status == 'delivered';
    deliveredTarget = delivered && claim != null
        ? (reportId: claim.reportId, foundItemId: claim.foundItemId)
        : null;
  }

  ClaimReviewCase? get selectedClaim {
    for (final claim in claims) {
      if (claim.claimId == selectedClaimId) return claim;
    }
    return claims.isEmpty ? null : claims.first;
  }

  bool get canReview =>
      !isOffline &&
      !isLoading &&
      !isBusy &&
      !accessDenied &&
      ownershipChecked &&
      selectedClaim != null;
  bool get canDeliver => canReview && identityChecked;

  Future<void> load({
    String? reportId,
    String? foundItemId,
    String? preferredClaimId,
  }) async {
    final generation = ++_generation;
    isLoading = true;
    message = null;
    claims = const [];
    ownershipChecked = false;
    identityChecked = false;
    _notify();
    final uid = authService.currentUserId;
    if (uid == null) {
      _deny();
      return;
    }
    try {
      isOffline = !await connectivity.isOnline();
      if (generation != _generation) return;
      if (isOffline) {
        if (!FoundInventoryRuntime.isVerified(uid)) {
          _deny();
          return;
        }
        cachedItemTitle = foundItemId == null
            ? null
            : FoundInventoryRuntime.cache.get(foundItemId)?.title;
        message = 'Offline: current claims and private details are unavailable. Retry online.';
        isLoading = false;
        _notify();
        return;
      }
      final roleError = await authService.verifyAdminRole();
      if (generation != _generation) return;
      if (roleError != null || authService.currentUserId != uid) {
        FoundInventoryRuntime.clear();
        _deny();
        return;
      }
      FoundInventoryRuntime.markVerified(uid);
      accessDenied = false;
      // A stale load must not publish its claims.
      final loaded = await repository.loadClaims(
        reportId: reportId,
        foundItemId: foundItemId,
      );
      if (generation != _generation || authService.currentUserId != uid) return;
      claims = loaded;
      selectedClaimId = claims.any((claim) => claim.claimId == preferredClaimId)
          ? preferredClaimId
          : (claims.isEmpty ? null : claims.first.claimId);
      _syncDeliveredWithSelection();
      if (claims.isEmpty) {
        message = 'No pending claims are available for review.';
      }
    } catch (_) {
      if (generation != _generation) return;
      isOffline = true;
      claims = const [];
      message =
          'Could not retrieve current claims. Check the connection and retry.';
    }
    if (generation != _generation) return;
    isLoading = false;
    _notify();
  }

  void selectClaim(String id) {
    // The selection cannot change while a review or delivery is running.
    if (isBusy || !claims.any((claim) => claim.claimId == id)) return;
    selectedClaimId = id;
    _syncDeliveredWithSelection();
    ownershipChecked = false;
    identityChecked = false;
    _notify();
  }

  void setOwnershipChecked(bool value) {
    ownershipChecked = value;
    _notify();
  }

  void setIdentityChecked(bool value) {
    identityChecked = value;
    _notify();
  }

  void clearWalkInEvidence() {
    walkInEvidence = null;
    ownershipChecked = false;
    identityChecked = false;
    _notify();
  }

  Future<bool> _online() async {
    try {
      if (await connectivity.isOnline()) return true;
    } catch (_) {}
    if (_disposed) return false;
    isOffline = true;
    claims = const [];
    message = 'Connection lost. Sensitive actions are disabled until you retry online.';
    ownershipChecked = false;
    identityChecked = false;
    _notify();
    return false;
  }

  Future<void> loadWalkInEvidence({
    required String reportId,
    required String foundItemId,
  }) async {
    walkInEvidence = null;
    ownershipChecked = false;
    identityChecked = false;
    if (!await _online()) return;
    if (await authService.verifyAdminRole() != null) {
      _deny();
      return;
    }
    if (_disposed) return;
    isBusy = true;
    message = null;
    _notify();
    try {
      final evidence = await repository.loadWalkInEvidence(
        reportId: reportId,
        foundItemId: foundItemId,
      );
      if (!_disposed) walkInEvidence = evidence;
    } catch (_) {
      if (!_disposed) {
        message = 'Could not load this report and item. Check the IDs and connection.';
      }
    } finally {
      isBusy = false;
      _notify();
    }
  }

  Future<bool> review({required bool approve}) async {
    final claim = selectedClaim;
    if (claim == null ||
        isBusy ||
        isOffline ||
        (approve && !ownershipChecked)) {
      return false;
    }
    if (!await _online()) return false;
    return _run(
      () => repository.reviewClaim(claim, approve: approve),
      claim.foundItemId,
      successMessage: 'Claim review recorded.',
    );
  }

  Future<bool> deliver() async {
    final claim = selectedClaim;
    if (!canDeliver || claim == null || !await _online()) return false;
    return _run(
      () => repository.deliverClaim(claim),
      claim.foundItemId,
      successMessage: 'Delivery recorded.',
      onCompleted: () {
        // Only the claim that was delivered can be finalized.
        if (selectedClaimId == claim.claimId) {
          _markDelivered(claim.reportId, claim.foundItemId);
        }
      },
    );
  }

  Future<bool> walkIn({
    required String reportId,
    required String foundItemId,
    required String studentEmail,
  }) async {
    if (isBusy ||
        isOffline ||
        walkInEvidence?.reportId != reportId.trim() ||
        walkInEvidence?.foundItemId != foundItemId.trim() ||
        !ownershipChecked ||
        !identityChecked ||
        reportId.trim().isEmpty ||
        foundItemId.trim().isEmpty ||
        studentEmail.trim().isEmpty ||
        !await _online()) {
      return false;
    }
    final report = reportId.trim();
    final item = foundItemId.trim();
    return _run(
      () => repository.deliverWalkIn(
        reportId: report,
        foundItemId: item,
        studentEmail: studentEmail.trim(),
      ),
      item,
      successMessage: 'Delivery recorded.',
      onCompleted: () => _markDelivered(report, item),
    );
  }

  Future<bool> close({
    required String reportId,
    required String foundItemId,
  }) async {
    if (!delivered || isBusy || isOffline || !await _online()) return false;
    return _run(
      () =>
          repository.closeReport(reportId: reportId, foundItemId: foundItemId),
      foundItemId,
      successMessage: 'Delivery recorded.',
    );
  }

  Future<bool> _run(
    Future<bool> Function() operation,
    String itemId, {
    required String successMessage,
    void Function()? onCompleted,
  }) async {
    isBusy = true;
    message = null;
    _notify();
    try {
      final result = await operation();
      if (_disposed) return result;
      if (result) changed = true;
      onCompleted?.call();
      message = successMessage;
      return result;
    } catch (_) {
      if (!_disposed) {
        message = 'Action could not be completed. Refresh and check current statuses.';
      }
      return false;
    } finally {
      // The server may have applied the change even if the answer was lost or
      // unconfirmed, so the cached item is always evicted (one extra read).
      FoundInventoryRuntime.cache.invalidate(itemId);
      isBusy = false;
      _notify();
    }
  }

  void _deny() {
    accessDenied = true;
    isLoading = false;
    claims = const [];
    cachedItemTitle = null;
    message = 'Administrator access is required.';
    _notify();
  }
}

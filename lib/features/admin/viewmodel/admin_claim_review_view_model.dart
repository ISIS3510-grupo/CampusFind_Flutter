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
  int _generation = 0;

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
    notifyListeners();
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
        notifyListeners();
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
      claims = await repository.loadClaims(
        reportId: reportId,
        foundItemId: foundItemId,
      );
      if (generation != _generation || authService.currentUserId != uid) return;
      selectedClaimId = claims.any((claim) => claim.claimId == preferredClaimId)
          ? preferredClaimId
          : (claims.isEmpty ? null : claims.first.claimId);
      delivered = selectedClaim?.status == 'delivered';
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
    isLoading = false;
    notifyListeners();
  }

  void selectClaim(String id) {
    if (!claims.any((claim) => claim.claimId == id)) return;
    selectedClaimId = id;
    delivered = selectedClaim?.status == 'delivered';
    ownershipChecked = false;
    identityChecked = false;
    notifyListeners();
  }

  void setOwnershipChecked(bool value) {
    ownershipChecked = value;
    notifyListeners();
  }

  void setIdentityChecked(bool value) {
    identityChecked = value;
    notifyListeners();
  }

  void clearWalkInEvidence() {
    walkInEvidence = null;
    ownershipChecked = false;
    identityChecked = false;
    notifyListeners();
  }

  Future<bool> _online() async {
    try {
      if (await connectivity.isOnline()) return true;
    } catch (_) {}
    isOffline = true;
    claims = const [];
    message = 'Connection lost. Sensitive actions are disabled until you retry online.';
    ownershipChecked = false;
    identityChecked = false;
    notifyListeners();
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
    isBusy = true;
    message = null;
    notifyListeners();
    try {
      walkInEvidence = await repository.loadWalkInEvidence(
        reportId: reportId,
        foundItemId: foundItemId,
      );
    } catch (_) {
      message =
          'Could not load this report and item. Check the IDs and connection.';
    } finally {
      isBusy = false;
      notifyListeners();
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
      deliveredNow: false,
    );
  }

  Future<bool> deliver() async {
    final claim = selectedClaim;
    if (!canDeliver || claim == null || !await _online()) return false;
    return _run(
      () => repository.deliverClaim(claim),
      claim.foundItemId,
      deliveredNow: true,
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
    return _run(
      () => repository.deliverWalkIn(
        reportId: reportId.trim(),
        foundItemId: foundItemId.trim(),
        studentEmail: studentEmail.trim(),
      ),
      foundItemId,
      deliveredNow: true,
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
      deliveredNow: true,
    );
  }

  Future<bool> _run(
    Future<bool> Function() operation,
    String itemId, {
    required bool deliveredNow,
  }) async {
    isBusy = true;
    message = null;
    notifyListeners();
    try {
      final result = await operation();
      if (result) {
        FoundInventoryRuntime.cache.invalidate(itemId);
        changed = true;
      }
      if (deliveredNow) delivered = true;
      message = deliveredNow ? 'Delivery recorded.' : 'Claim review recorded.';
      return result;
    } catch (_) {
      message =
          'Action could not be completed. Refresh and check current statuses.';
      return false;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  void _deny() {
    accessDenied = true;
    isLoading = false;
    claims = const [];
    cachedItemTitle = null;
    message = 'Administrator access is required.';
    notifyListeners();
  }
}

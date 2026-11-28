import 'package:flutter/material.dart';

import '../data/firestore_admin_claim_review_repository.dart';
import '../domain/claim_review_case.dart';
import '../domain/ownership_comparison.dart';
import '../viewmodel/admin_claim_review_view_model.dart';
import 'admin_delivery_navigation.dart';
import 'admin_walk_in_screen.dart';

class AdminClaimReviewScreen extends StatefulWidget {
  const AdminClaimReviewScreen({
    super.key,
    this.reportId,
    this.foundItemId,
    this.claimId,
    this.viewModel,
  });

  final String? reportId;
  final String? foundItemId;
  final String? claimId;
  final AdminClaimReviewViewModel? viewModel;

  @override
  State<AdminClaimReviewScreen> createState() => _AdminClaimReviewScreenState();
}

class _AdminClaimReviewScreenState extends State<AdminClaimReviewScreen> {
  late final AdminClaimReviewViewModel _model;
  late final bool _ownsModel;

  @override
  void initState() {
    super.initState();
    _ownsModel = widget.viewModel == null;
    _model =
        widget.viewModel ??
        AdminClaimReviewViewModel(
          repository: FirestoreAdminClaimReviewRepository(),
        );
    _model.load(
      reportId: widget.reportId,
      foundItemId: widget.foundItemId,
      preferredClaimId: widget.claimId,
    );
  }

  @override
  void dispose() {
    if (_ownsModel) _model.dispose();
    super.dispose();
  }

  void _back() => Navigator.of(context).pop(_model.changed);

  Future<void> _reload() async {
    await _model.load(
      reportId: widget.reportId,
      foundItemId: widget.foundItemId,
      preferredClaimId: _model.selectedClaimId,
    );
  }

  Future<void> _review(bool approve) async {
    final result = await _model.review(approve: approve);
    if (result && mounted) await _reload();
  }

  Future<void> _deliver() async {
    final success = await _model.deliver();
    if (!mounted) return;
    if (!success) {
      if (_model.message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_model.message!)));
      }
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delivery recorded'),
        content: const Text('The claim and item were updated successfully.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (mounted) returnToAdminDashboard(context);
  }

  Future<void> _close() async {
    // Close the report and item of the delivery that finished (claim), not the current selection or the editable fields.
    final target = _model.deliveredTarget;
    if (target == null) return;
    final result = await _model.close(
      reportId: target.reportId,
      foundItemId: target.foundItemId,
    );
    if (result && mounted) _back();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: ListenableBuilder(
      listenable: _model,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          automaticallyImplyLeading: false,
          title: const Text('Claim review', style: TextStyle(fontSize: 28)),
          actions: [
            IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              onPressed: _back,
            ),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 36),
              children: [
                const Text(
                  'Final handoff is always in person',
                  style: TextStyle(fontSize: 13, color: Color(0xFF999798)),
                ),
                const SizedBox(height: 22),
                if (_model.isLoading)
                  const Center(child: CircularProgressIndicator()),
                if (_model.accessDenied)
                  const Text('Administrator access is required.'),
                if (_model.message != null) ...[
                  Text(
                    _model.message!,
                    style: TextStyle(
                      color: _model.isOffline
                          ? Colors.deepOrange
                          : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!_model.delivered)
                    TextButton(
                      onPressed: _model.isBusy ? null : _reload,
                      child: const Text('Retry'),
                    ),
                  const SizedBox(height: 12),
                ],
                if (_model.cachedItemTitle != null && _model.isOffline)
                  Text('Recently viewed item: ${_model.cachedItemTitle}'),
                if (!_model.isLoading &&
                    !_model.accessDenied &&
                    !_model.isOffline)
                  _claimContent(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _claimContent() {
    final claim = _model.selectedClaim;
    if (claim == null) {
      return widget.foundItemId == null
          ? const SizedBox.shrink()
          : _walkInButton();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_model.claims.length > 1) ...[
          DropdownButtonFormField<String>(
            initialValue: claim.claimId,
            decoration: const InputDecoration(labelText: 'Select claim'),
            items: [
              for (final candidate in _model.claims)
                DropdownMenuItem(
                  value: candidate.claimId,
                  child: Text(
                    '${candidate.claimantName} · ${candidate.reportTitle}',
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) _model.selectClaim(id);
            },
          ),
          const SizedBox(height: 16),
        ],
        _claimantCard(claim),
        const SizedBox(height: 26),
        _sectionTitle('Compare claim answers'),
        _outlined(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Found: ${claim.foundItemTitle} · Lost: ${claim.reportTitle}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF737373)),
              ),
              const SizedBox(height: 5),
              _detail('Student’s answer', claim.ownershipAnswer),
              _detail('Private item detail', claim.foundPrivateDetail),
              _detail('Report’s private detail', claim.reportPrivateDetail),
              const SizedBox(height: 9),
              Text(
                'Advisory comparison: ${_comparisonLabel(claim)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Text(
                'Staff must verify ownership independently.',
                style: TextStyle(fontSize: 12, color: Color(0xFF737373)),
              ),
            ],
          ),
        ),
        if (!_model.delivered) ...[
          _check(
            claim.foundPrivateDetail?.trim().isNotEmpty == true
                ? 'I compared the private ownership details and verified ownership.'
                : 'No private item detail is recorded. I verified ownership using other evidence.',
            _model.ownershipChecked,
            _model.setOwnershipChecked,
          ),
          const SizedBox(height: 14),
          if (claim.status == 'pending')
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _model.isBusy || _model.isOffline
                        ? null
                        : () => _review(false),
                    child: const Text('Reject claim'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _model.canReview ? () => _review(true) : null,
                    child: const Text('Approve ownership'),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 22),
          _physicalCheck(),
          const SizedBox(height: 18),
          _deliveryButton(onPressed: _model.canDeliver ? _deliver : null),
          const SizedBox(height: 12),
          _walkInButton(),
        ] else ...[
          const SizedBox(height: 20),
          const Text('Physical delivery has been recorded.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _model.isBusy ? null : _close,
            child: const Text('Finalize and close report'),
          ),
        ],
      ],
    );
  }

  Widget _claimantCard(ClaimReviewCase claim) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFFFEFD05),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Claimant',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          claim.claimantName,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        Text(claim.claimantEmail, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        Text(
          claim.ownershipAnswer?.isNotEmpty == true
              ? 'Digital ownership answers submitted'
              : 'Digital ownership answer unavailable',
          style: const TextStyle(fontSize: 13),
        ),
      ],
    ),
  );

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
    ),
  );

  String _comparisonLabel(ClaimReviewCase claim) {
    if (claim.foundPrivateDetail?.trim().isNotEmpty != true) {
      return 'Cannot compare: private item detail not recorded';
    }
    if (claim.ownershipAnswer?.trim().isNotEmpty != true) {
      return 'Cannot compare: student answer unavailable';
    }
    return switch (compareOwnership(
      claim.foundPrivateDetail,
      claim.ownershipAnswer,
    ).verdict) {
      'LIKELY_MATCH' => 'Private item detail matches',
      'PARTIAL_MATCH' => 'Private item detail partially matches',
      _ => 'Private item detail does not match',
    };
  }

  Widget _outlined(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE2DEDE)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );

  Widget _detail(String label, String? value) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Text(
      '$label: ${value?.isNotEmpty == true ? value : 'Not recorded'}',
      style: const TextStyle(fontSize: 14),
    ),
  );

  Widget _check(String label, bool value, ValueChanged<bool> change) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: _outlined(
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: _model.isBusy || _model.isOffline
            ? null
            : (v) => change(v ?? false),
        title: Text(label, style: const TextStyle(fontSize: 13)),
      ),
    ),
  );

  Widget _physicalCheck() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionTitle('Physical identity check'),
      _outlined(
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _model.identityChecked,
          onChanged: _model.isBusy || _model.isOffline
              ? null
              : (v) => _model.setIdentityChecked(v ?? false),
          title: const Text(
            'I physically verified the Uniandes ID and confirmed it matches the claimant and institutional email.',
            style: TextStyle(fontSize: 13),
          ),
        ),
      ),
      const SizedBox(height: 18),
      const Text(
        'Only after the physical check and handoff should the item be marked delivered.',
        style: TextStyle(fontSize: 13, color: Color(0xFF999798)),
      ),
    ],
  );

  Widget _deliveryButton({required VoidCallback? onPressed}) => SizedBox(
    height: 52,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(backgroundColor: Colors.black),
      child: const Text(
        'Verify ID & mark as delivered',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      ),
    ),
  );

  Widget _walkInButton() => SizedBox(
    height: 42,
    child: OutlinedButton(
      onPressed:
          _model.isOffline ||
              _model.isBusy ||
              (widget.foundItemId ?? _model.selectedClaim?.foundItemId) == null
          ? null
          : () async {
              final itemId =
                  widget.foundItemId ?? _model.selectedClaim!.foundItemId;
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => AdminWalkInScreen(foundItemId: itemId),
                ),
              );
              if (changed == true && mounted) {
                _model.changed = true;
                _back();
              }
            },
      child: const Text('Register walk-in delivery instead'),
    ),
  );
}

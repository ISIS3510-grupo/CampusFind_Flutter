import 'package:flutter/material.dart';

import '../data/firestore_admin_claim_review_repository.dart';
import '../domain/claim_review_case.dart';
import '../domain/ownership_comparison.dart';
import '../viewmodel/admin_claim_review_view_model.dart';

class AdminClaimReviewScreen extends StatefulWidget {
  const AdminClaimReviewScreen({
    super.key,
    this.reportId,
    this.foundItemId,
    this.claimId,
    this.walkIn = false,
    this.viewModel,
  });

  final String? reportId;
  final String? foundItemId;
  final String? claimId;
  final bool walkIn;
  final AdminClaimReviewViewModel? viewModel;

  @override
  State<AdminClaimReviewScreen> createState() => _AdminClaimReviewScreenState();
}

class _AdminClaimReviewScreenState extends State<AdminClaimReviewScreen> {
  late final AdminClaimReviewViewModel _model;
  late final bool _ownsModel;
  late final TextEditingController _reportController;
  final _emailController = TextEditingController();
  bool _walkIn = false;

  @override
  void initState() {
    super.initState();
    _ownsModel = widget.viewModel == null;
    _model =
        widget.viewModel ??
        AdminClaimReviewViewModel(
          repository: FirestoreAdminClaimReviewRepository(),
        );
    _reportController = TextEditingController(text: widget.reportId);
    _walkIn = widget.walkIn;
    _model.load(
      reportId: widget.reportId,
      foundItemId: widget.foundItemId,
      preferredClaimId: widget.claimId,
    );
  }

  @override
  void dispose() {
    _reportController.dispose();
    _emailController.dispose();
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
    await _model.deliver();
  }

  Future<void> _walkInDelivery() async {
    final reportId = _reportController.text.trim();
    final itemId = widget.foundItemId ?? _model.selectedClaim?.foundItemId;
    if (itemId == null) return;
    await _model.walkIn(
      reportId: reportId,
      foundItemId: itemId,
      studentEmail: _emailController.text,
    );
  }

  Future<void> _close() async {
    // Close the report and item of the delivery that finished (claim or
    // walk-in), not the current selection or the editable fields.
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
                if (_model.message != null &&
                    !(_walkIn &&
                        _model.message ==
                            'No pending claims are available for review.')) ...[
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
                  if (_walkIn) _walkInContent() else _claimContent(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _claimContent() {
    final claim = _model.selectedClaim;
    if (claim == null) return const SizedBox.shrink();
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
        _sectionTitle('Found item and lost report'),
        _outlined(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Found: ${claim.foundItemTitle}'),
              const SizedBox(height: 8),
              Text('Lost: ${claim.reportTitle}'),
              const SizedBox(height: 8),
              Text('Claim: ${claim.status}'),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _sectionTitle('Compare claim answers'),
        _outlined(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detail('Student’s answer', claim.ownershipAnswer),
              _detail('Private item detail', claim.foundPrivateDetail),
              _detail('Report’s private detail', claim.reportPrivateDetail),
              const SizedBox(height: 9),
              Text(
                'Advisory comparison: ${compareOwnership(claim.foundPrivateDetail, claim.ownershipAnswer).verdict}',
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
            'I compared the private ownership details and verified ownership.',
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

  Widget _walkInContent() {
    final itemId = widget.foundItemId ?? _model.selectedClaim?.foundItemId;
    final evidence = _model.walkInEvidence;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('Register walk-in delivery'),
        TextField(
          controller: _reportController,
          onChanged: (_) => _model.clearWalkInEvidence(),
          decoration: const InputDecoration(labelText: 'Lost report ID'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Student’s institutional email',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _model.isBusy || itemId == null
              ? null
              : () => _model.loadWalkInEvidence(
                  reportId: _reportController.text.trim(),
                  foundItemId: itemId,
                ),
          child: const Text('Load ownership details'),
        ),
        if (!_model.delivered && evidence != null) ...[
          const SizedBox(height: 18),
          _outlined(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Found: ${evidence.itemTitle}'),
                Text('Lost: ${evidence.reportTitle}'),
                _detail('Private item detail', evidence.foundPrivateDetail),
                _detail(
                  'Report’s private detail',
                  evidence.reportPrivateDetail,
                ),
              ],
            ),
          ),
          _check(
            'I compared the private ownership details and verified ownership.',
            _model.ownershipChecked,
            _model.setOwnershipChecked,
          ),
          _physicalCheck(),
          const SizedBox(height: 18),
          _deliveryButton(
            onPressed:
                _model.ownershipChecked &&
                    _model.identityChecked &&
                    !_model.isBusy &&
                    !_model.isOffline
                ? _walkInDelivery
                : null,
          ),
        ],
        if (_model.delivered) ...[
          const SizedBox(height: 18),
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
        const Text(
          'Digital ownership answers submitted',
          style: TextStyle(fontSize: 13),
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
      onPressed: _model.isOffline || _model.isBusy
          ? null
          : () {
              setState(() {
                _walkIn = true;
                _reportController.text = _model.selectedClaim?.reportId ?? '';
              });
            },
      child: const Text('Register walk-in delivery instead'),
    ),
  );
}

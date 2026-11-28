import 'package:flutter/material.dart';

import '../../../core/widgets/storage_image.dart';
import '../../admin/presentation/admin_claim_review_screen.dart';
import '../../admin/presentation/admin_walk_in_screen.dart';
import '../data/firestore_found_inventory_repository.dart';
import '../domain/found_inventory_item.dart';
import '../viewmodel/found_inventory_detail_view_model.dart';

typedef InventoryAction = Future<bool> Function(String itemId);

class FoundInventoryDetailScreen extends StatefulWidget {
  const FoundInventoryDetailScreen({
    super.key,
    required this.itemId,
    this.viewModel,
    this.onOpenClaimReview,
    this.onRegisterWalkInDelivery,
  });

  final String itemId;
  final FoundInventoryDetailViewModel? viewModel;
  // Optional hooks used by navigation tests and host integrations.
  final InventoryAction? onOpenClaimReview;
  final InventoryAction? onRegisterWalkInDelivery;

  @override
  State<FoundInventoryDetailScreen> createState() =>
      _FoundInventoryDetailScreenState();
}

class _FoundInventoryDetailScreenState
    extends State<FoundInventoryDetailScreen> {
  late final FoundInventoryDetailViewModel _viewModel;
  late final bool _ownsViewModel;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel =
        widget.viewModel ??
        FoundInventoryDetailViewModel(
          repository: FirestoreFoundInventoryRepository(),
        );
    _viewModel.load(widget.itemId);
  }

  @override
  void didUpdateWidget(FoundInventoryDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemId != oldWidget.itemId) _viewModel.load(widget.itemId);
  }

  @override
  void dispose() {
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  Future<void> _perform(InventoryAction? action, String pendingMessage) async {
    if (!_viewModel.canUseOnlineActions) return;
    if (!await _viewModel.checkOnlineBeforeAction()) return;
    if (!mounted) return;
    if (action == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(pendingMessage)));
      return;
    }
    // The item the action ran on; the screen may show another one when the
    // action finishes.
    final itemId = widget.itemId;
    try {
      final changed = await action(itemId);
      if (changed) {
        _changed = true;
        _viewModel.invalidate(itemId);
        if (mounted && widget.itemId == itemId) {
          await _viewModel.refresh(itemId);
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to complete the action. Retry online.'),
          ),
        );
      }
    }
  }

  Future<bool> _openClaimReview(String itemId) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => AdminClaimReviewScreen(foundItemId: itemId),
        ),
      ) ??
      false;

  Future<bool> _openWalkIn(String itemId) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => AdminWalkInScreen(foundItemId: itemId),
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) => Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            automaticallyImplyLeading: false,
            title: const Text('Found inventory item'),
            actions: [
              IconButton(
                tooltip: 'Refresh item',
                icon: const Icon(Icons.refresh),
                onPressed: _viewModel.isLoading
                    ? null
                    : () => _viewModel.refresh(widget.itemId),
              ),
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).pop(_changed),
              ),
            ],
          ),
          body: SafeArea(child: _body()),
        ),
      ),
    );
  }

  Widget _body() {
    if (_viewModel.isLoading && _viewModel.item == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_viewModel.accessDenied) {
      return const Center(child: Text('Administrator access is required.'));
    }
    return RefreshIndicator(
      onRefresh: () => _viewModel.refresh(widget.itemId),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
        children: [
          if (_viewModel.message != null) ...[
            MaterialBanner(
              content: Text(_viewModel.message!),
              actions: [
                TextButton(
                  onPressed: _viewModel.isLoading
                      ? null
                      : () => _viewModel.refresh(widget.itemId),
                  child: const Text('Retry'),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_viewModel.item case final item?) ..._itemContent(item),
        ],
      ),
    );
  }

  List<Widget> _itemContent(FoundInventoryItem item) => [
    Text(
      '${_statusLabel(item.status)} · ${item.title}',
      style: const TextStyle(fontSize: 10, color: Color(0xFF999999)),
    ),
    const SizedBox(height: 14),
    ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        height: 185,
        width: double.infinity,
        child: StorageImage(
          path: item.photoPath,
          placeholder: Container(
            color: const Color(0xFFE2DEDE),
            alignment: Alignment.center,
            child: const Icon(Icons.image_outlined, color: Color(0xFF999999)),
          ),
        ),
      ),
    ),
    const SizedBox(height: 20),
    Text(
      item.title,
      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w500),
    ),
    const SizedBox(height: 7),
    Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFFEFD05),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Text(
            _statusLabel(item.status),
            style: const TextStyle(fontSize: 11),
          ),
        ),
      ),
    ),
    const SizedBox(height: 22),
    const Text(
      'Found at',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    ),
    const SizedBox(height: 5),
    Text(
      '${item.locationName} · ${_date(item.foundAt)}',
      style: const TextStyle(fontSize: 13),
    ),
    const SizedBox(height: 21),
    const Text(
      'Private ownership detail',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    ),
    const SizedBox(height: 6),
    Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE2DEDE)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock, size: 18),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              _viewModel.privateOwnershipDetail ??
                  _viewModel.privateMessage ??
                  'Loading private detail…',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 24),
    SizedBox(
      height: 43,
      child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: Colors.black),
        onPressed: _viewModel.canUseOnlineActions
            ? () => _perform(
                widget.onOpenClaimReview ?? _openClaimReview,
                'Claim review is pending (A06).',
              )
            : null,
        child: const Text('Open claim review'),
      ),
    ),
    const SizedBox(height: 8),
    SizedBox(
      height: 39,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.black,
          side: const BorderSide(color: Colors.black),
        ),
        onPressed: _viewModel.canUseOnlineActions
            ? () => _perform(
                widget.onRegisterWalkInDelivery ?? _openWalkIn,
                'Walk-in delivery registration is pending.',
              )
            : null,
        child: const Text('Register walk-in delivery'),
      ),
    ),
  ];

  String _statusLabel(String status) => status.isEmpty
      ? 'Unknown'
      : '${status[0].toUpperCase()}${status.substring(1)}';

  String _date(DateTime? date) {
    if (date == null) return 'Date unavailable';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}';
  }
}

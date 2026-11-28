import 'package:flutter/material.dart';

import '../../../core/widgets/storage_image.dart';
import '../../found_inventory/data/firestore_found_inventory_repository.dart';
import '../../found_inventory/domain/found_inventory_item.dart';
import '../../found_inventory/viewmodel/found_inventory_detail_view_model.dart';
import '../data/firestore_walk_in_repository.dart';
import '../viewmodel/admin_walk_in_view_model.dart';
import 'admin_delivery_navigation.dart';

class AdminWalkInScreen extends StatefulWidget {
  const AdminWalkInScreen({
    super.key,
    required this.foundItemId,
    this.viewModel,
  });

  final String foundItemId;
  final AdminWalkInViewModel? viewModel;

  @override
  State<AdminWalkInScreen> createState() => _AdminWalkInScreenState();
}

class _AdminWalkInScreenState extends State<AdminWalkInScreen> {
  late final AdminWalkInViewModel _model;
  late final bool _ownsModel;
  final _emailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ownsModel = widget.viewModel == null;
    _model =
        widget.viewModel ??
        AdminWalkInViewModel(
          inventory: FoundInventoryDetailViewModel(
            repository: FirestoreFoundInventoryRepository(),
          ),
          repository: FirestoreWalkInDeliveryRepository(),
          disposeInventory: true,
        );
    _model.load(widget.foundItemId);
  }

  @override
  void dispose() {
    _emailController.dispose();
    if (_ownsModel) _model.dispose();
    super.dispose();
  }

  Future<void> _deliver() async {
    if (!await _model.deliver(widget.foundItemId) || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Walk-in delivery recorded'),
        content: const Text(
          'The item and student report were updated successfully.',
        ),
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) => Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        automaticallyImplyLeading: false,
        title: const Text('Item details', style: TextStyle(fontSize: 28)),
        actions: [
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: _model.isBusy
                ? null
                : () => Navigator.of(context).pop(_model.changed),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _model.refresh(widget.foundItemId),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  children: [
                    const Text(
                      'Review the item and register a walk-in delivery',
                      style: TextStyle(fontSize: 13, color: Color(0xFF999798)),
                    ),
                    const SizedBox(height: 20),
                    if (_model.inventory.isLoading)
                      const Center(child: CircularProgressIndicator()),
                    if (_model.inventory.accessDenied)
                      const Text('Administrator access is required.'),
                    if (_model.inventory.message != null) ...[
                      Text(_model.inventory.message!),
                      TextButton(
                        onPressed: _model.isBusy
                            ? null
                            : () => _model.refresh(widget.foundItemId),
                        child: const Text('Retry'),
                      ),
                    ],
                    if (_model.inventory.item case final item?) ...[
                      _itemCard(item),
                      const SizedBox(height: 34),
                      const Text(
                        'Uniandes email',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 5),
                      TextField(
                        controller: _emailController,
                        enabled:
                            !_model.isBusy &&
                            !_model.inventory.isOffline &&
                            item.status == 'available',
                        keyboardType: TextInputType.emailAddress,
                        onChanged: _model.setEmail,
                        decoration: InputDecoration(
                          hintText: 'student@uniandes.edu.co',
                          errorText:
                              _model.email.isNotEmpty && !_model.emailValid
                              ? 'Enter a valid Uniandes email.'
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _model.identityChecked,
                        onChanged:
                            _model.isBusy ||
                                _model.inventory.isOffline ||
                                item.status != 'available'
                            ? null
                            : (value) =>
                                  _model.setIdentityChecked(value ?? false),
                        title: const Text(
                          'Physical identity verification',
                          style: TextStyle(fontSize: 14),
                        ),
                        subtitle: const Text(
                          'I checked the physical Uniandes ID, confirmed this email, and verified the student owns the item.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                    if (_model.error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _model.error!,
                        style: const TextStyle(color: Colors.deepOrange),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _model.canDeliver ? _deliver : null,
                  style: FilledButton.styleFrom(backgroundColor: Colors.black),
                  child: _model.isBusy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Create report & mark as delivered',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _itemCard(FoundInventoryItem item) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE2DEDE)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 84,
                height: 108,
                child: StorageImage(
                  path: item.photoPath,
                  fit: BoxFit.cover,
                  placeholder: Container(
                    color: const Color(0xFFE2DEDE),
                    alignment: Alignment.center,
                    child: const Icon(Icons.image_outlined),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEFD05),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        _capitalize(item.status),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Category: ${_capitalize(item.category)}'),
                  Text('Found: ${item.locationName}'),
                  Text(_date(item.foundAt)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Characteristics',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 5),
        Text(
          _model.inventory.privateOwnershipDetail ??
              _model.inventory.privateMessage ??
              'Private characteristics unavailable.',
        ),
      ],
    ),
  );

  String _capitalize(String value) => value.isEmpty
      ? 'Unknown'
      : '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}';

  String _date(DateTime? value) {
    if (value == null) return 'Registration date unavailable';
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
    return '${months[value.month - 1]} ${value.day} · '
        '${TimeOfDay.fromDateTime(value).format(context)}';
  }
}

import 'dart:io';

import 'package:flutter/material.dart';

import '../viewmodel/register_found_item_view_model.dart';
import 'admin_navigation.dart';

const _border = Color(0xFFE2DEDE);
const _grey = Color(0xFF999798);

// A02 - Register found item (staff).
class RegisterFoundItemScreen extends StatefulWidget {
  const RegisterFoundItemScreen({super.key, this.viewModel});

  final RegisterFoundItemViewModel? viewModel;

  @override
  State<RegisterFoundItemScreen> createState() =>
      _RegisterFoundItemScreenState();
}

class _RegisterFoundItemScreenState extends State<RegisterFoundItemScreen> {
  late final RegisterFoundItemViewModel _viewModel;
  late final bool _ownsViewModel;
  final _title = TextEditingController();
  final _private = TextEditingController();
  String? _shownMessage;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? RegisterFoundItemViewModel();
    _viewModel.addListener(_showMessage);
    _viewModel.start();
  }

  @override
  void dispose() {
    _viewModel.removeListener(_showMessage);
    if (_ownsViewModel) _viewModel.dispose();
    _title.dispose();
    _private.dispose();
    super.dispose();
  }

  void _showMessage() {
    final message = _viewModel.message;
    if (!mounted || message == null || message == _shownMessage) return;
    _shownMessage = message;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    _shownMessage = null;
    final status = await _viewModel.submit(
      title: _title.text,
      // Like the Kotlin form, the short description is the public text.
      description: _title.text,
      privateCharacteristics: _private.text,
    );
    if (!mounted) return;
    if (status == RegisterStatus.sent || status == RegisterStatus.queued) {
      _title.clear();
      _private.clear();
    }
  }

  Future<void> _choosePhoto() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (camera == null) return;
    await (camera ? _viewModel.takePhoto() : _viewModel.pickFromGallery());
  }

  static String _dateTime(DateTime value) {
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
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    final period = value.hour < 12 ? 'AM' : 'PM';
    return '${months[value.month - 1]} ${value.day} · $hour:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      bottomNavigationBar: const AdminBottomNav(current: AdminTab.register),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Register found item',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Create a traceable inventory record',
                          style: TextStyle(fontSize: 12, color: _grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_viewModel.isOffline)
                const _Banner(
                  icon: Icons.cloud_off,
                  text:
                      'Offline: items are saved on this phone and sent when '
                      'the connection returns.',
                ),
              if (_viewModel.pending > 0)
                _Banner(
                  icon: Icons.schedule_send,
                  text:
                      '${_viewModel.pending} item${_viewModel.pending == 1 ? '' : 's'} '
                      'waiting to be sent.',
                ),
              const Text('Category', style: _labelStyle),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                key: ValueKey('category-${_viewModel.category}'),
                initialValue: _viewModel.category.isEmpty
                    ? null
                    : _viewModel.category,
                isExpanded: true,
                decoration: _decoration('Select category'),
                items: [
                  for (final category in RegisterFoundItemViewModel.categories)
                    DropdownMenuItem(
                      value: category,
                      child: Text(
                        category[0].toUpperCase() + category.substring(1),
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) _viewModel.selectCategory(value);
                },
              ),
              const SizedBox(height: 14),
              _Field(
                controller: _title,
                label: 'Description',
                hint: 'Black USB-C charger',
              ),
              const SizedBox(height: 14),
              const Text('Found location', style: _labelStyle),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                key: ValueKey('location-${_viewModel.locationName}'),
                initialValue: _viewModel.locationName,
                isExpanded: true,
                decoration: _decoration('Library · 3rd floor'),
                items: [
                  for (final location in _viewModel.locations)
                    DropdownMenuItem(
                      value: location.name,
                      child: Text(
                        location.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _viewModel.selectLocation,
              ),
              const SizedBox(height: 14),
              const Text('Date and time', style: _labelStyle),
              const SizedBox(height: 6),
              // The record time is the moment the item is registered (the
              // rules set createdAt on the server), so it is not editable.
              InputDecorator(
                decoration: _decoration(''),
                child: Text(
                  _dateTime(DateTime.now()),
                  style: const TextStyle(fontSize: 15),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Photo', style: _labelStyle),
              const SizedBox(height: 6),
              _PhotoBox(
                path: _viewModel.photoPath,
                onPick: _choosePhoto,
                onRemove: _viewModel.removePhoto,
              ),
              const SizedBox(height: 14),
              _Field(
                controller: _private,
                label: 'Private ownership detail',
                hint: 'Example: serial / unique mark',
              ),
              const SizedBox(height: 6),
              const Text(
                'Do not publish private ownership details. Only staff see '
                'them, to verify the owner when the item is claimed.',
                style: TextStyle(fontSize: 11, color: _grey),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _viewModel.isSaving ? null : _submit,
                  child: _viewModel.isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _viewModel.isOffline
                              ? 'Save on this phone'
                              : 'Register item',
                          style: const TextStyle(fontSize: 16),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _labelStyle = TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w600,
  color: Colors.black,
);

InputDecoration _decoration(String hint, {IconData? icon}) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(color: _grey, fontSize: 14),
  prefixIcon: icon == null ? null : Icon(icon, size: 20, color: _grey),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: _border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: Colors.black, width: 1.5),
  ),
);

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
  });

  final TextEditingController controller;
  final String label;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _labelStyle),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          decoration: _decoration(hint),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

class _PhotoBox extends StatelessWidget {
  const _PhotoBox({
    required this.path,
    required this.onPick,
    required this.onRemove,
  });

  final String? path;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final photo = path;
    if (photo == null) {
      return InkWell(
        onTap: onPick,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _border),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.image, color: _grey),
              SizedBox(width: 12),
              Text(
                'Capture or upload photo',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 170,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(File(photo), fit: BoxFit.cover, cacheWidth: 800),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.white),
                color: Colors.black,
                tooltip: 'Remove photo',
                icon: const Icon(Icons.close),
                onPressed: onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

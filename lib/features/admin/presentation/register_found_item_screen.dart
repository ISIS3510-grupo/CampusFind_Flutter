import 'dart:io';

import 'package:flutter/material.dart';

import '../viewmodel/register_found_item_view_model.dart';

const _yellow = Color(0xFFFEFD05);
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
    if (status == RegisterStatus.sent || status == RegisterStatus.queued) {
      _title.clear();
      _private.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _yellow,
        foregroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
        title: const Text('Register found item'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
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
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in RegisterFoundItemViewModel.categories)
                    ChoiceChip(
                      label: Text(
                        category[0].toUpperCase() + category.substring(1),
                      ),
                      selected: _viewModel.category == category,
                      selectedColor: _yellow,
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: _border),
                      showCheckmark: false,
                      onSelected: (_) => _viewModel.selectCategory(category),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _Field(
                controller: _title,
                label: 'Short description',
                hint: 'Black USB-C charger',
              ),
              const SizedBox(height: 16),
              const Text('Where did you find it?', style: _labelStyle),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(_viewModel.locationName),
                initialValue: _viewModel.locationName,
                isExpanded: true,
                decoration: _decoration('Select location'),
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
              const SizedBox(height: 16),
              const Text('Photo (optional)', style: _labelStyle),
              const SizedBox(height: 8),
              _PhotoBox(
                path: _viewModel.photoPath,
                onCamera: _viewModel.takePhoto,
                onGallery: _viewModel.pickFromGallery,
                onRemove: _viewModel.removePhoto,
              ),
              const SizedBox(height: 16),
              _Field(
                controller: _private,
                label: 'Private ownership detail',
                hint: 'Example: serial / unique mark',
                maxLines: 2,
                icon: Icons.lock_outline,
              ),
              const SizedBox(height: 6),
              const Text(
                'Do not publish private ownership details. Only staff see '
                'them, to verify the owner when the item is claimed.',
                style: TextStyle(fontSize: 12, color: _grey),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 50,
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
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.black,
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Cancel'),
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
    this.maxLines = 1,
    this.icon,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final int maxLines;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _labelStyle),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          maxLines: maxLines,
          textCapitalization: TextCapitalization.sentences,
          decoration: _decoration(hint, icon: icon),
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
    required this.onCamera,
    required this.onGallery,
    required this.onRemove,
  });

  final String? path;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final photo = path;
    return Container(
      height: 170,
      decoration: BoxDecoration(
        color: const Color(0xFFEBE8E8),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: photo == null
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _PhotoButton(
                  icon: Icons.photo_camera_outlined,
                  label: 'Camera',
                  onTap: onCamera,
                ),
                const SizedBox(width: 28),
                _PhotoButton(
                  icon: Icons.photo_library_outlined,
                  label: 'Gallery',
                  onTap: onGallery,
                ),
              ],
            )
          : Stack(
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
    );
  }
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

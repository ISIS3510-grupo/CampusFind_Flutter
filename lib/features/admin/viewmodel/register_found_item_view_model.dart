import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/connectivity_service.dart';
import '../../../data_sources/item_remote_data_source.dart';
import '../../../models/campus_locations.dart';
import '../../auth/data/auth_service.dart';
import '../../reports/data/photo_picker.dart';
import '../data/found_item_registration_repository.dart';
import '../domain/found_item_registration_repository.dart';
import '../domain/found_item_draft.dart';

enum RegisterStatus { idle, saving, sent, queued, failed }

// Register found item (A02): a staff member records an item handed in at the
// Lost & Found office, with its photo and the private characteristics used
// later to verify the owner.
class RegisterFoundItemViewModel extends ChangeNotifier {
  RegisterFoundItemViewModel({
    FoundItemRegistrationRepository? repository,
    ConnectivityService? connectivity,
    PhotoPicker photoPicker = const CameraPhotoPicker(),
    Future<List<CampusLocation>> Function()? loadLocations,
    AuthService authService = const AuthService(),
    DateTime Function()? clock,
  }) : _repository = repository ?? FirestoreFoundItemRegistrationRepository(),
       _connectivity = connectivity ?? DeviceConnectivityService(),
       _photoPicker = photoPicker,
       _loadLocations =
           loadLocations ??
           (() => const ItemRemoteDataSource().getCampusLocations()),
       _authService = authService,
       _clock = clock ?? DateTime.now;

  static const categories = [
    'electronics',
    'documents',
    'keys',
    'bags',
    'clothing',
    'accessories',
    'other',
  ];

  final FoundItemRegistrationRepository _repository;
  final ConnectivityService _connectivity;
  final PhotoPicker _photoPicker;
  final Future<List<CampusLocation>> Function() _loadLocations;
  final AuthService _authService;
  final DateTime Function() _clock;

  StreamSubscription<bool>? _connectionSubscription;
  bool _disposed = false;

  List<CampusLocation> _locations = defaultUniandesLocations;
  List<CampusLocation> get locations => _locations;

  String _category = '';
  String get category => _category;

  String? _locationName;
  String? get locationName => _locationName;

  String? _photoPath;
  String? get photoPath => _photoPath;

  bool _isOffline = false;
  bool get isOffline => _isOffline;

  int _pending = 0;
  int get pending => _pending;

  RegisterStatus _status = RegisterStatus.idle;
  RegisterStatus get status => _status;
  bool get isSaving => _status == RegisterStatus.saving;

  String? _message;
  String? get message => _message;

  Future<void> start() async {
    _connectionSubscription ??= _connectivity.onlineChanges.listen(
      _onConnectionChanged,
    );
    _isOffline = !await _connectivity.isOnline();
    _pending = await _safeCount();
    _notify();
    if (_isOffline) return;
    try {
      final loaded = await _loadLocations().timeout(const Duration(seconds: 8));
      if (loaded.isNotEmpty) {
        _locations = loaded;
        // A building chosen from the local catalog may not exist in the
        // loaded one; the dropdown cannot show a value that is not listed.
        if (!loaded.any((location) => location.name == _locationName)) {
          _locationName = null;
        }
      }
    } catch (_) {
      // Keeps the local campus catalog.
    }
    _notify();
  }

  void selectCategory(String value) {
    _category = value;
    _notify();
  }

  void selectLocation(String? value) {
    _locationName = value;
    _notify();
  }

  Future<void> takePhoto() => _pick(_photoPicker.takePhoto);
  Future<void> pickFromGallery() => _pick(_photoPicker.pickFromGallery);

  void removePhoto() {
    _photoPath = null;
    _notify();
  }

  Future<void> _pick(Future<String?> Function() picker) async {
    try {
      final path = await picker();
      if (path != null) {
        _photoPath = path;
        _notify();
      }
    } catch (_) {
      _message = 'The photo could not be opened.';
      _notify();
    }
  }

  String? validate({required String title}) {
    if (title.trim().length < 3) return 'Write a title of at least 3 letters.';
    if (_category.isEmpty) return 'Choose a category.';
    if (_locationName == null) return 'Choose where the item was found.';
    return null;
  }

  Future<RegisterStatus> submit({
    required String title,
    required String description,
    required String privateCharacteristics,
  }) async {
    if (isSaving) return _status;
    final error = validate(title: title);
    final uid = _authService.currentUserId;
    if (error != null || uid == null) {
      _message = error ?? 'Please sign in again.';
      _status = RegisterStatus.failed;
      _notify();
      return _status;
    }

    _status = RegisterStatus.saving;
    _message = null;
    _notify();

    CampusLocation? place;
    for (final location in _locations) {
      if (location.name == _locationName) place = location;
    }
    final draft = FoundItemDraft(
      id: _repository.newId(),
      reporterUid: uid,
      title: title.trim(),
      category: _category,
      publicDescription: description.trim(),
      privateCharacteristics: privateCharacteristics.trim(),
      locationName: _locationName!,
      latitude: place?.latitude,
      longitude: place?.longitude,
      photoLocalPath: _photoPath,
      registeredAt: _clock(),
    );

    try {
      final result = await _repository.register(draft);
      _status = result == RegistrationResult.sent
          ? RegisterStatus.sent
          : RegisterStatus.queued;
      _message = result == RegistrationResult.sent
          ? 'Found item registered.'
          : 'No connection. The item is saved on this phone and will be sent '
                'automatically.';
      _reset();
    } catch (_) {
      _status = RegisterStatus.failed;
      _message = 'The item could not be registered. Check your staff access.';
    }
    _pending = await _safeCount();
    _notify();
    return _status;
  }

  void _reset() {
    _category = '';
    _locationName = null;
    _photoPath = null;
  }

  Future<void> _onConnectionChanged(bool online) async {
    _isOffline = !online;
    _notify();
    if (!online) return;
    try {
      final sent = await _repository.syncPending();
      if (sent > 0) {
        _message =
            'Connection restored. $sent pending item${sent == 1 ? '' : 's'} sent.';
      }
    } catch (error) {
      debugPrint('Found item outbox sync failed: $error');
    }
    _pending = await _safeCount();
    _notify();
  }

  Future<int> _safeCount() async {
    try {
      return await _repository.pendingCount();
    } catch (_) {
      return _pending;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _connectionSubscription?.cancel();
    super.dispose();
  }
}

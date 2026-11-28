import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/network/connectivity_service.dart';
import '../data_sources/item_remote_data_source.dart';
import '../features/analytics/services/report_registration_performance_tracker.dart';
import '../models/campus_locations.dart';
import '../models/item_model.dart';
import '../services/location_service.dart';

//itemviewmodel is incharge of logical vlaidations

class ItemViewModel extends ChangeNotifier {
  ItemViewModel({
    ItemRemoteDataSource? itemRemoteDataSource,
    ItemRemoteDataSource? itemDao,
    LocationService? locationService,
    FirebaseAuth? firebaseAuth,
    ReportRegistrationPerformanceTracker tracker =
        const ReportRegistrationPerformanceTracker(),
    ConnectivityService? connectivity,
  }) : _itemRemoteDataSource =
           itemRemoteDataSource ?? itemDao ?? const ItemRemoteDataSource(),
       _locationService = locationService ?? LocationService(),
       _firebaseAuth = firebaseAuth,
       _tracker = tracker,
       _connectivity = connectivity ?? DeviceConnectivityService() {
    _listenConnectivity();
  }

  final ItemRemoteDataSource _itemRemoteDataSource;
  final LocationService _locationService;
  final FirebaseAuth? _firebaseAuth;
  // Emilio's BQ: measures how long registering a report takes.
  final ReportRegistrationPerformanceTracker _tracker;
  final ConnectivityService _connectivity;
  StreamSubscription<bool>? _connectivitySub;

  bool _connectionRestoredEvent = false;
  bool get connectionRestoredEvent => _connectionRestoredEvent;

  void consumeConnectionRestoredEvent() {
    _connectionRestoredEvent = false;
  }

  void _listenConnectivity() {
    try {
      _connectivitySub = _connectivity.onlineChanges.listen((online) {
        if (online && isOffline) {
          // The "restored" message is emitted by loadPrioritizedLocations
          // only after the refreshed locations are applied.
          loadPrioritizedLocations();
        } else if (!online && !isOffline) {
          isOffline = true;
          notifyListeners();
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  bool isLoading = false;
  bool isLoadingLocation = false;
  bool isOffline = false;
  String? errorMessage;

  List<CampusLocation> locations = defaultUniandesLocations;
  CampusLocation? selectedLocation;

  /// Lee los edificios de Firestore y el GPS, ordena los edificios por
  /// cercanía y preselecciona el primero.
  Future<void> loadPrioritizedLocations() async {
    isLoadingLocation = true;
    notifyListeners();

    final wasOffline = isOffline;
    final online = await _connectivity.isOnline();
    if (!online) {
      isOffline = true;
      _applyLocations(defaultUniandesLocations);
      return;
    }

    try {
      final buildings = await _itemRemoteDataSource
          .getCampusLocations()
          .timeout(const Duration(seconds: 10));
      // The connection may have dropped while the read was running (Firestore
      // can answer from its cache), so the state follows the latest check.
      isOffline = !await _connectivity.isOnline();
      _applyLocations(
        buildings.isNotEmpty ? buildings : defaultUniandesLocations,
        restored: wasOffline && !isOffline,
      );
    } catch (error) {
      final isNetworkError =
          error is TimeoutException ||
          error.toString().toLowerCase().contains('network') ||
          (error is FirebaseException &&
              const [
                'unavailable',
                'deadline-exceeded',
                'network-request-failed',
              ].contains(error.code));
      isOffline = isNetworkError;
      debugPrint('Campus locations not loaded: $error');
      // A failed refresh keeps the local catalog and does not say "updated".
      _applyLocations(defaultUniandesLocations);
    }
  }

  void _applyLocations(
    List<CampusLocation> baseLocations, {
    bool restored = false,
  }) {
    _locationService.getCurrentLocation((position) {
      if (position != null) {
        locations = _locationService.sortByDistance(
          userLat: position.latitude,
          userLng: position.longitude,
          locations: baseLocations,
        );
      } else {
        locations = baseLocations;
      }
      // Keep the building the user chose if it is still in the list; the
      // nearest one is only the default when there is no valid choice.
      final chosen = selectedLocation;
      CampusLocation? kept;
      if (chosen != null) {
        for (final location in locations) {
          if (location.id == chosen.id || location.name == chosen.name) {
            kept = location;
            break;
          }
        }
      }
      selectedLocation =
          kept ?? (locations.isNotEmpty ? locations.first : null);
      if (restored) _connectionRestoredEvent = true;
      isLoadingLocation = false;
      notifyListeners();
    });
  }

  void selectLocation(CampusLocation? location) {
    selectedLocation = location;
    notifyListeners();
  }

  /// Crea el reporte. El resultado llega por [onDone] (true = guardado).
  void reportItem({
    required String reportType,
    required String title,
    required String description,
    required String category,
    required void Function(bool ok) onDone,
  }) {
    if (isLoading) return; //tells if there is a process

    final userUid = (_firebaseAuth ?? FirebaseAuth.instance).currentUser?.uid;
    final building = selectedLocation;

    if (userUid == null || userUid.isEmpty) {
      errorMessage = 'Please sign in before reporting an item.';
      notifyListeners();
      onDone(false);
      return;
    }
    if (building == null) {
      errorMessage = 'Please select a location.';
      notifyListeners();
      onDone(false);
      return;
    }

    isLoading = true;
    errorMessage = null;
    notifyListeners();

    final item = ItemModel(
      title: title,
      description: description,
      category: category,
      location: GeoPoint(building.latitude, building.longitude),
    );

    // The RemoteDataSource answers with callbacks, the Completer turns them into the

    _tracker
        .measure<void>(
          reportType: reportType,
          uid: userUid,
          operation: () {
            final saved =
                Completer<
                  void
                >(); // Completer translates RemoteDataSource's callbacks
            _itemRemoteDataSource.insertItem(
              item,
              reportType: reportType,
              userUid: userUid,
              locationName: building.name,
              onSuccess: saved.complete, //callback success
              onError: saved.completeError, //callback failure
            );
            return saved.future; // what is going to happen when RemoteDataSource is finished (ticket)
          },
        )
        .then((_) {
          isLoading = false;
          notifyListeners();
          onDone(true);
        })
        .catchError((Object error) {
          isLoading = false;
          errorMessage = error.toString();
          notifyListeners();
          onDone(false);
        });
  }
}

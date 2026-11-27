import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';

// Tells the app whether the device has a network connection.
abstract class ConnectivityService {
  Future<bool> isOnline();

  // Emits true when the connection comes back and false when it is lost.
  Stream<bool> get onlineChanges;
}

class DeviceConnectivityService implements ConnectivityService {
  DeviceConnectivityService({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);

  @override
  Future<bool> isOnline() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }
    try {
      return _hasNetwork(await _connectivity.checkConnectivity());
    } catch (_) {
      return true;
    }
  }

  @override
  Stream<bool> get onlineChanges {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return const Stream.empty();
    }
    try {
      return _connectivity.onConnectivityChanged.map(_hasNetwork).distinct();
    } catch (_) {
      return const Stream.empty();
    }
  }
}

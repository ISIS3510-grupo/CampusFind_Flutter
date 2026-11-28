import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../../core/network/connectivity_service.dart';
import '../domain/found_item_draft.dart';
import 'found_item_outbox.dart';

enum RegistrationResult { sent, queued }

// Registers found items from the office (A02). Writes to Firestore when there
// is a connection and keeps the item in the SQLite outbox when there is not
// (or when Firestore does not answer in time). Pending items are sent again
// when the connection comes back.
abstract class FoundItemRegistrationRepository {
  String newId();
  Future<RegistrationResult> register(FoundItemDraft draft);
  Future<int> syncPending();
  Future<int> pendingCount();
}

class FirestoreFoundItemRegistrationRepository
    implements FoundItemRegistrationRepository {
  FirestoreFoundItemRegistrationRepository({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    FoundItemOutbox? outbox,
    ConnectivityService? connectivity,
    this.timeout = const Duration(seconds: 10),
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _storage = storage ?? FirebaseStorage.instance,
       _outbox = outbox ?? SqfliteFoundItemOutbox(),
       _connectivity = connectivity ?? DeviceConnectivityService();

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final FoundItemOutbox _outbox;
  final ConnectivityService _connectivity;
  final Duration timeout;

  // Avoids two syncs sending the same rows at the same time.
  Future<int>? _runningSync;

  @override
  String newId() => _firestore.collection('foundItems').doc().id;

  @override
  Future<RegistrationResult> register(FoundItemDraft draft) async {
    if (!await _connectivity.isOnline()) {
      await _outbox.save(draft);
      return RegistrationResult.queued;
    }
    try {
      await _send(draft).timeout(timeout);
      return RegistrationResult.sent;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') rethrow;
      await _outbox.save(draft);
      return RegistrationResult.queued;
    } on TimeoutException {
      await _outbox.save(draft);
      return RegistrationResult.queued;
    } on SocketException {
      await _outbox.save(draft);
      return RegistrationResult.queued;
    }
  }

  @override
  Future<int> syncPending() => _runningSync ??= _sync().whenComplete(() {
    _runningSync = null;
  });

  Future<int> _sync() async {
    if (!await _connectivity.isOnline()) return 0;
    var sent = 0;
    for (final draft in await _outbox.pending()) {
      try {
        await _send(draft).timeout(timeout);
        await _outbox.remove(draft.id);
        sent++;
      } catch (error) {
        await _outbox.markFailed(draft.id, error.toString());
        // The connection dropped again: the rest waits for the next sync.
        if (error is TimeoutException || error is SocketException) break;
      }
    }
    return sent;
  }

  @override
  Future<int> pendingCount() => _outbox.count();

  // Order required by the rules: photo first (photoPath can only be set when
  // the item is created), then the public item, then its private part.
  // Every step is idempotent, so a retry after a partial failure is safe.
  Future<void> _send(FoundItemDraft draft) async {
    final itemRef = _firestore.collection('foundItems').doc(draft.id);
    final existing = await itemRef.get(const GetOptions(source: Source.server));

    if (!existing.exists) {
      String? photoPath;
      if (draft.hasPhoto && await File(draft.photoLocalPath!).exists()) {
        photoPath = 'foundItems/${draft.id}.jpg';
        await _storage
            .ref(photoPath)
            .putFile(
              File(draft.photoLocalPath!),
              SettableMetadata(contentType: 'image/jpeg'),
            );
      }
      await itemRef.set({
        'reporterUid': draft.reporterUid,
        'title': draft.title,
        'category': draft.category,
        'publicDescription': draft.publicDescription,
        'status': 'available',
        'locationName': draft.locationName,
        if (draft.latitude != null) 'latitude': draft.latitude,
        if (draft.longitude != null) 'longitude': draft.longitude,
        'photoPath': ?photoPath,
        'createdAt': FieldValue.serverTimestamp(),
        'semesterId': await _currentSemester(),
        'donationEligible': false,
        'donationStatus': 'none',
      });
    }

    if (draft.privateCharacteristics.trim().isNotEmpty) {
      final privateRef = _firestore
          .collection('foundItemPrivate')
          .doc(draft.id);
      final privateDoc = await privateRef.get(
        const GetOptions(source: Source.server),
      );
      if (!privateDoc.exists) {
        await privateRef.set({
          'privateCharacteristics': draft.privateCharacteristics.trim(),
        });
      }
    }
  }

  Future<String> _currentSemester() async {
    try {
      final config = await _firestore
          .collection('appConfig')
          .doc('general')
          .get();
      final value = config.data()?['currentSemesterId'];
      if (value is String && RegExp(r'^\d{4}-[12]$').hasMatch(value)) {
        return value;
      }
    } catch (_) {}
    final now = DateTime.now();
    return '${now.year}-${now.month <= 6 ? 1 : 2}';
  }
}

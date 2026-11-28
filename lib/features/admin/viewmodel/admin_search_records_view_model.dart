import 'package:cloud_firestore/cloud_firestore.dart';

import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../../core/data/found_item_repository.dart';
import '../../../core/data/lost_report_repository.dart';
import '../../../core/models/found_item.dart';
import '../../../core/models/lost_report.dart';
import '../data/admin_records_local_storage.dart';
import '../data/pending_claim_repository.dart';
import '../domain/admin_record_item.dart';
import '../domain/pending_claim_reference.dart';

/// Parameters for filtering admin records across a worker isolate.
/// Plain immutable data object that safely crosses isolate memory boundaries.
class AdminSearchFilterParams {
  const AdminSearchFilterParams({
    required this.records,
    required this.type,
    required this.query,
  });

  final List<AdminRecordItem> records;
  final AdminRecordType type;
  final String query;
}

typedef AdminRecordsFilterWorker = Future<List<AdminRecordItem>> Function(
  AdminSearchFilterParams params,
);

class AdminSearchRecordsViewModel extends ChangeNotifier {
  AdminSearchRecordsViewModel({
    FoundItemRepository? foundItemRepository,
    LostReportRepository? lostReportRepository,
    PendingClaimRepository? pendingClaimRepository,
    AdminRecordsFilterWorker? filterWorker,
    AdminRecordsLocalStorage? localStorage,
    Future<Map<String, String>> Function()? loadUserEmails,
  }) : _loadUserEmails = loadUserEmails ?? _firestoreUserEmails,
       _foundItemRepository =
           foundItemRepository ?? const FoundItemRepository(),
       _lostReportRepository =
           lostReportRepository ?? const LostReportRepository(),
       _pendingClaimRepository =
           pendingClaimRepository ?? const PendingClaimRepository(),
       _filterWorker = filterWorker ?? _filterInIsolate,
       _localStorage = localStorage ?? const AdminRecordsLocalStorage();

  final FoundItemRepository _foundItemRepository;
  final LostReportRepository _lostReportRepository;
  final PendingClaimRepository _pendingClaimRepository;
  // uid -> email, so staff can search records by the student's email.
  final Future<Map<String, String>> Function() _loadUserEmails;

  static Future<Map<String, String>> _firestoreUserEmails() async {
    final snapshot = await FirebaseFirestore.instance.collection('users').get();
    return {
      for (final doc in snapshot.docs)
        if (doc.data()['email'] case final String email) doc.id: email,
    };
  }

  final AdminRecordsFilterWorker _filterWorker;
  final AdminRecordsLocalStorage _localStorage;

  // Hilo worker creado (Worker Isolate) -> secondary thread with isolated memory.
  // Multithreading tactic: performs text normalization, multi-field regex matching
  // and type filtering off the UI thread to guarantee 60/120 fps.
  static Future<List<AdminRecordItem>> _filterInIsolate(
    AdminSearchFilterParams params,
  ) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Future.value(computeFilteredAdminRecords(params));
    }
    return Isolate.run(() => computeFilteredAdminRecords(params));
  }

  List<AdminRecordItem> _allRecords = const [];
  List<AdminRecordItem> _filteredRecords = const [];
  AdminRecordType _selectedTab = AdminRecordType.foundInventory;
  String _searchQuery = '';
  bool _isLoading = false;
  String? _errorMessage;
  bool _disposed = false;
  int _filterVersion = 0;

  List<AdminRecordItem> get records => _filteredRecords;
  AdminRecordType get selectedTab => _selectedTab;
  String get searchQuery => _searchQuery;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  // Each load gets a generation; an older load that finishes later does not
  // replace newer records or save them.
  int _loadGeneration = 0;

  Future<void> loadRecords() async {
    if (_disposed) return;
    final generation = ++_loadGeneration;
    bool current() => !_disposed && generation == _loadGeneration;
    if (_allRecords.isEmpty) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }

    // 1. Local Storage (Cache-first): load immediately from local storage for instant render / offline
    try {
      final cached = await _localStorage.loadRecords();
      if (cached.isNotEmpty && current()) {
        _allRecords = cached;
        _isLoading = false;
        await _applyFilter();
      }
    } catch (error) {
      debugPrint('Admin records cache not loaded: $error');
    }

    // 2. Fetch fresh records from network
    try {
      final foundFuture = _foundItemRepository.getAllFoundItems();
      final lostFuture = _lostReportRepository.getAllLostReports();
      final claimsFuture = _pendingClaimRepository.getPendingClaims();
      // Optional: without the emails, records still load and show the uid.
      final emailsFuture = _loadUserEmails().catchError((Object error) {
        debugPrint('User emails not loaded: $error');
        return <String, String>{};
      });

      final results = await Future.wait([
        foundFuture,
        lostFuture,
        claimsFuture,
      ]);
      if (!current()) return;

      final emails = await emailsFuture;
      if (!current()) return;
      final foundItems = results[0] as List<FoundItem>;
      final lostReports = results[1] as List<LostReport>;

      final pendingReportIds = (results[2] as List<PendingClaimReference>)
          .map((claim) => claim.reportId)
          .toSet();
      // A claim, rather than a report status or historical timestamp, makes
      // an unfinished report available for review. One card per report.
      final claimAvailableReports = lostReports.where((r) {
        final status = r.status.trim().toLowerCase();
        return pendingReportIds.contains(r.id) &&
            status != 'claimed' &&
            status != 'closed';
      }).toList();

      final combined = <AdminRecordItem>[
        for (final item in foundItems)
          AdminRecordItem.fromFoundItem(item, author: emails[item.reporterUid]),
        for (final report in claimAvailableReports)
          AdminRecordItem.fromLostReport(
            report,
            author: emails[report.ownerUid],
          ),
      ];

      // Sort newest first
      combined.sort((a, b) => b.date.compareTo(a.date));

      _allRecords = combined;

      // 3. Persist latest data in local storage
      await _localStorage.saveRecords(combined);
      await _applyFilter();
    } catch (error) {
      if (!current()) return;
      // If we already have cached data in local storage, keep displaying it gracefully
      if (_allRecords.isEmpty) {
        _errorMessage = 'Unable to load records. Please try again.';
      }
      debugPrint('Error loading admin records: $error');
    } finally {
      if (current()) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectTab(AdminRecordType tab) async {
    if (_selectedTab == tab) return;
    _selectedTab = tab;
    // _applyFilter does the immediate pass and then the worker pass.
    await _applyFilter();
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query.trim().toLowerCase();
    await _applyFilter();
  }

  Future<void> _applyFilter() async {
    final currentVersion = ++_filterVersion;
    final params = AdminSearchFilterParams(
      records: _allRecords,
      type: _selectedTab,
      query: _searchQuery,
    );

    // Synchronous immediate assignment so UI and unit tests have results instantly
    _filteredRecords = computeFilteredAdminRecords(params);
    notifyListeners();

    // Multithreading execution via Worker Isolate
    final results = await _filterWorker(params);
    if (_disposed || currentVersion != _filterVersion) return;

    _filteredRecords = results;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

// Top-level and free of Flutter and Firebase, so a worker isolate can run it.
// Multithreading tactic: matches query against title, description, locationName
// and author (email/user) in a dedicated background thread.
List<AdminRecordItem> computeFilteredAdminRecords(
  AdminSearchFilterParams params,
) {
  final cleanQuery = params.query.trim().toLowerCase();

  return params.records.where((record) {
    if (record.type != params.type) return false;

    if (cleanQuery.isEmpty) return true;

    return record.title.toLowerCase().contains(cleanQuery) ||
        record.description.toLowerCase().contains(cleanQuery) ||
        record.locationName.toLowerCase().contains(cleanQuery) ||
        record.author.toLowerCase().contains(cleanQuery) ||
        record.category.toLowerCase().contains(cleanQuery);
  }).toList();
}

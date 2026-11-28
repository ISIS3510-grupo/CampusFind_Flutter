import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

class FoundItem {
  static final DateTime unknownCreatedAt = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  const FoundItem({
    required this.id,
    required this.reporterUid,
    required this.category,
    required this.title,
    required this.publicDescription,
    required this.status,
    required this.locationName,
    this.latitude,
    this.longitude,
    this.photoPath,
    required this.semesterId,
    required this.donationEligible,
    required this.donationStatus,
    required this.createdAt,
  });

  factory FoundItem.fromFirestore(String id, Map<String, dynamic> data) {
    // Unknown or malformed dates become the epoch, so they sort last and do
    // not change on every reload (using "now" made them look new).
    DateTime parseCreatedAt(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      if (val is String) return DateTime.tryParse(val) ?? unknownCreatedAt;
      return unknownCreatedAt;
    }

    return FoundItem(
      id: id,
      reporterUid: (data['reporterUid'] ?? '') as String,
      category: (data['category'] ?? 'others') as String,
      title: (data['title'] ?? 'Found Item') as String,
      publicDescription:
          (data['publicDescription'] ?? data['description'] ?? '') as String,
      status: (data['status'] ?? 'available') as String,
      locationName: (data['locationName'] ?? 'Campus') as String,
      latitude: (data['latitude'] as num?)?.toDouble(),
      longitude: (data['longitude'] as num?)?.toDouble(),
      photoPath: data['photoPath'] as String?,
      semesterId: (data['semesterId'] ?? '2026-2') as String,
      donationEligible: (data['donationEligible'] ?? false) as bool,
      donationStatus: (data['donationStatus'] ?? 'none') as String,
      createdAt: parseCreatedAt(data['createdAt']),
    );
  }

  // Firestore document ID, separate from the document fields.
  final String id;
  final String reporterUid;
  final String category;
  final String title;
  final String publicDescription;
  final String status;
  final String locationName;
  final double? latitude;
  final double? longitude;
  // Firebase Storage path of the photo, e.g. "lostReports/{id}.jpg".
  final String? photoPath;
  final String semesterId;
  final bool donationEligible;
  final String donationStatus;
  final DateTime createdAt;
}

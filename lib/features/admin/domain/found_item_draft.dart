// A found item that a staff member registered at the Lost & Found office (A02).
// It is kept in the local SQLite outbox until Firestore confirms it, so the
// id is generated on the phone and every retry writes the same document.
class FoundItemDraft {
  const FoundItemDraft({
    required this.id,
    required this.reporterUid,
    required this.title,
    required this.category,
    required this.publicDescription,
    required this.privateCharacteristics,
    required this.locationName,
    required this.registeredAt,
    this.latitude,
    this.longitude,
    this.photoLocalPath,
    this.attempts = 0,
    this.lastError,
  });

  final String id;
  final String reporterUid;
  final String title;
  final String category;
  final String publicDescription;
  final String privateCharacteristics;
  final String locationName;
  final double? latitude;
  final double? longitude;
  final String? photoLocalPath;
  final DateTime registeredAt;
  final int attempts;
  final String? lastError;

  bool get hasPhoto => photoLocalPath != null && photoLocalPath!.isNotEmpty;

  FoundItemDraft copyWith({
    String? photoLocalPath,
    int? attempts,
    String? lastError,
  }) {
    return FoundItemDraft(
      id: id,
      reporterUid: reporterUid,
      title: title,
      category: category,
      publicDescription: publicDescription,
      privateCharacteristics: privateCharacteristics,
      locationName: locationName,
      latitude: latitude,
      longitude: longitude,
      photoLocalPath: photoLocalPath ?? this.photoLocalPath,
      registeredAt: registeredAt,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
    );
  }

  // Row of the found_item_outbox table.
  Map<String, Object?> toRow() => {
    'id': id,
    'reporter_uid': reporterUid,
    'title': title,
    'category': category,
    'public_description': publicDescription,
    'private_characteristics': privateCharacteristics,
    'location_name': locationName,
    'latitude': latitude,
    'longitude': longitude,
    'photo_local_path': photoLocalPath,
    'registered_at': registeredAt.millisecondsSinceEpoch,
    'attempts': attempts,
    'last_error': lastError,
  };

  factory FoundItemDraft.fromRow(Map<String, Object?> row) {
    return FoundItemDraft(
      id: row['id']! as String,
      reporterUid: row['reporter_uid']! as String,
      title: row['title']! as String,
      category: row['category']! as String,
      publicDescription: (row['public_description'] as String?) ?? '',
      privateCharacteristics: (row['private_characteristics'] as String?) ?? '',
      locationName: (row['location_name'] as String?) ?? '',
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      photoLocalPath: row['photo_local_path'] as String?,
      registeredAt: DateTime.fromMillisecondsSinceEpoch(
        row['registered_at']! as int,
      ),
      attempts: (row['attempts'] as int?) ?? 0,
      lastError: row['last_error'] as String?,
    );
  }
}

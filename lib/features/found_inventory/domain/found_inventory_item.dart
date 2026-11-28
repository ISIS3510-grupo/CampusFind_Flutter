import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// Public fields from foundItems. Sensitive fields never enter the RAM cache.
class FoundInventoryItem {
  const FoundInventoryItem({
    required this.id,
    required this.title,
    required this.status,
    required this.locationName,
    required this.foundAt,
    this.photoPath,
    this.category = '',
  });

  factory FoundInventoryItem.fromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    final timestamp = data['createdAt'];
    return FoundInventoryItem(
      id: id,
      title: data['title'] as String? ?? 'Untitled item',
      status: data['status'] as String? ?? 'unknown',
      locationName: data['locationName'] as String? ?? 'Location unavailable',
      foundAt: timestamp is Timestamp ? timestamp.toDate() : null,
      photoPath: data['photoPath'] as String?,
      category: data['category'] as String? ?? '',
    );
  }

  final String id;
  final String title;
  final String status;
  final String locationName;
  final DateTime? foundAt;
  final String? photoPath;
  final String category;
}

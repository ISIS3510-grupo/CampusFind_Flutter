import '../../../core/models/found_item.dart';
import '../../../core/models/lost_report.dart';

enum AdminRecordType { lostReport, foundInventory }

/// Unified domain representation for records viewed by administrators in A03.
class AdminRecordItem {
  const AdminRecordItem({
    required this.id,
    required this.type,
    required this.title,
    required this.description,
    required this.category,
    required this.locationName,
    this.author = '',
    this.photoPath,
    required this.date,
    required this.status,
  });

  // [author] is the reporter's email when it is known, else the uid.
  factory AdminRecordItem.fromFoundItem(FoundItem item, {String? author}) {
    return AdminRecordItem(
      id: item.id,
      type: AdminRecordType.foundInventory,
      title: item.title,
      description: item.publicDescription,
      category: item.category,
      locationName: item.locationName,
      author: author ?? item.reporterUid,
      photoPath: item.photoPath,
      date: item.createdAt,
      status: item.status,
    );
  }

  factory AdminRecordItem.fromLostReport(LostReport report, {String? author}) {
    return AdminRecordItem(
      id: report.id,
      type: AdminRecordType.lostReport,
      title: report.title,
      description: report.description,
      category: report.category,
      locationName: report.locationName,
      author: author ?? report.ownerUid,
      photoPath: report.photoPath,
      date: report.reportedAt,
      status: report.status,
    );
  }

  final String id;
  final AdminRecordType type;
  final String title;
  final String description;
  final String category;
  final String locationName;
  final String author;
  final String? photoPath;
  final DateTime date;
  final String status;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'title': title,
    'description': description,
    'category': category,
    'locationName': locationName,
    'author': author,
    'photoPath': photoPath,
    'date': date.toIso8601String(),
    'status': status,
  };

  factory AdminRecordItem.fromJson(Map<String, dynamic> json) {
    return AdminRecordItem(
      id: json['id'] as String,
      type: json['type'] == AdminRecordType.lostReport.name
          ? AdminRecordType.lostReport
          : AdminRecordType.foundInventory,
      title: json['title'] as String,
      description: (json['description'] ?? '') as String,
      category: (json['category'] ?? '') as String,
      locationName: (json['locationName'] ?? '') as String,
      author: (json['author'] ?? '') as String,
      photoPath: json['photoPath'] as String?,
      date: DateTime.parse(json['date'] as String),
      status: (json['status'] ?? '') as String,
    );
  }
}

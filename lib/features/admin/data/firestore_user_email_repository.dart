import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/user_email_repository.dart';

class FirestoreUserEmailRepository implements UserEmailRepository {
  const FirestoreUserEmailRepository({this.firestore});

  final FirebaseFirestore? firestore;

  // Admins can list users (Firestore rules), so one read covers all records.
  @override
  Future<Map<String, String>> loadEmails() async {
    final snapshot = await (firestore ?? FirebaseFirestore.instance)
        .collection('users')
        .get();
    return {
      for (final doc in snapshot.docs)
        if (doc.data()['email'] case final String email) doc.id: email,
    };
  }
}

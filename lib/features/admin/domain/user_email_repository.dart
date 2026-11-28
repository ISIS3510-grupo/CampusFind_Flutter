// uid -> email of the app users, so staff can search records by email.
abstract class UserEmailRepository {
  Future<Map<String, String>> loadEmails();
}

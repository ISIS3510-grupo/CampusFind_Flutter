import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

// Relational local storage of the staff side of the app (Sprint 4, Jhostin).
//
// - found_item_outbox: found items registered at the office (A02) that
//   Firestore has not confirmed yet. One row per item, keyed by the id
//   generated on the phone.
// - dashboard_snapshot: last metrics and BQ result shown in the admin
//   dashboard (A01), so the dashboard opens with data when there is no
//   connection.
class AdminLocalDatabase {
  AdminLocalDatabase._();

  static const fileName = 'campusfind_admin.db';
  static const outboxTable = 'found_item_outbox';
  static const snapshotTable = 'dashboard_snapshot';

  static Future<Database>? _database;

  // A single connection for the whole process.
  static Future<Database> open() => _database ??= _open();

  static Future<Database> _open() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      p.join(directory, fileName),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $outboxTable (
            id TEXT PRIMARY KEY,
            reporter_uid TEXT NOT NULL,
            title TEXT NOT NULL,
            category TEXT NOT NULL,
            public_description TEXT NOT NULL,
            private_characteristics TEXT NOT NULL,
            location_name TEXT NOT NULL,
            latitude REAL,
            longitude REAL,
            photo_local_path TEXT,
            registered_at INTEGER NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_outbox_registered_at '
          'ON $outboxTable (registered_at)',
        );
        await db.execute('''
          CREATE TABLE $snapshotTable (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }
}

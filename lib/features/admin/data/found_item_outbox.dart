import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../domain/found_item_draft.dart';
import 'admin_local_database.dart';

// Found items waiting to be written to Firestore. Abstract so the ViewModel
// and the repository can be tested without SQLite.
abstract class FoundItemOutbox {
  Future<void> save(FoundItemDraft draft);
  Future<List<FoundItemDraft>> pending();
  Future<int> count();
  Future<void> markFailed(String id, String error);
  Future<void> remove(String id);
}

class SqfliteFoundItemOutbox implements FoundItemOutbox {
  SqfliteFoundItemOutbox({Future<Database> Function()? database})
    : _database = database ?? AdminLocalDatabase.open;

  final Future<Database> Function() _database;

  static const _table = AdminLocalDatabase.outboxTable;

  @override
  Future<void> save(FoundItemDraft draft) async {
    final db = await _database();
    // The camera/gallery file lives in a cache folder that the system can
    // clean, so the photo is copied next to the database before queueing.
    final kept = draft.hasPhoto
        ? draft.copyWith(photoLocalPath: await _keepPhoto(draft))
        : draft;
    await db.insert(
      _table,
      kept.toRow(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<FoundItemDraft>> pending() async {
    final db = await _database();
    final rows = await db.query(_table, orderBy: 'registered_at ASC');
    return rows.map(FoundItemDraft.fromRow).toList();
  }

  @override
  Future<int> count() async {
    final db = await _database();
    final result = await db.rawQuery('SELECT COUNT(*) AS total FROM $_table');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  @override
  Future<void> markFailed(String id, String error) async {
    final db = await _database();
    await db.rawUpdate(
      'UPDATE $_table SET attempts = attempts + 1, last_error = ? WHERE id = ?',
      [error, id],
    );
  }

  @override
  Future<void> remove(String id) async {
    final db = await _database();
    final rows = await db.query(
      _table,
      columns: ['photo_local_path'],
      where: 'id = ?',
      whereArgs: [id],
    );
    await db.delete(_table, where: 'id = ?', whereArgs: [id]);
    final photo = rows.isEmpty ? null : rows.first['photo_local_path'];
    if (photo is String && photo.contains('pending_found_photos')) {
      final file = File(photo);
      if (await file.exists()) await file.delete();
    }
  }

  Future<String> _keepPhoto(FoundItemDraft draft) async {
    final source = File(draft.photoLocalPath!);
    if (draft.photoLocalPath!.contains('pending_found_photos')) {
      return source.path;
    }
    final support = await getApplicationSupportDirectory();
    final folder = Directory('${support.path}/pending_found_photos');
    await folder.create(recursive: true);
    final copy = await source.copy('${folder.path}/${draft.id}.jpg');
    return copy.path;
  }
}

import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'models.dart';

class LocalStore {
  final Database db;
  LocalStore(this.db);
  static Future<LocalStore> open({
    DatabaseFactory? factory,
    String? databasePath,
  }) async {
    final selected = factory ?? databaseFactory;
    final location =
        databasePath ??
        path.join(await selected.getDatabasesPath(), 'rebound_v2.db');
    final db = await selected.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id=1), body TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE saved_assessments (id TEXT PRIMARY KEY, body TEXT NOT NULL, saved_at TEXT NOT NULL)',
          );
        },
      ),
    );
    return LocalStore(db);
  }

  Future<SkinProfile> profile() async {
    final rows = await db.query('profile', where: 'id=1');
    return rows.isEmpty
        ? const SkinProfile()
        : SkinProfile.fromJson(
            Json.from(jsonDecode(rows.first['body'] as String)),
          );
  }

  Future<void> saveProfile(SkinProfile profile) async {
    await db.insert('profile', {
      'id': 1,
      'body': jsonEncode(profile.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<AssessmentResult>> saved() async {
    final rows = await db.query('saved_assessments', orderBy: 'saved_at DESC');
    return rows
        .map(
          (r) => AssessmentResult(Json.from(jsonDecode(r['body'] as String))),
        )
        .toList();
  }

  Future<void> save(AssessmentResult assessment) async {
    await db.insert('saved_assessments', {
      'id': assessment.id,
      'body': jsonEncode(assessment.data),
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Deletes a result and returns a way to put it back where it was.
  Future<Future<void> Function()> delete(String id) async {
    final rows = await db.query(
      'saved_assessments',
      where: 'id=?',
      whereArgs: [id],
    );
    await db.delete('saved_assessments', where: 'id=?', whereArgs: [id]);
    return () async {
      for (final row in rows) {
        await db.insert(
          'saved_assessments',
          row,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    };
  }

  Future<void> clear() async {
    await db.transaction((tx) async {
      await tx.delete('profile');
      await tx.delete('saved_assessments');
    });
  }

  Future<void> close() => db.close();
}

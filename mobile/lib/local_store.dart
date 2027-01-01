import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'models.dart';

class LocalStore {
  final Database db;
  LocalStore(this.db);

  /// Since version 2.
  static const _drafts =
      'CREATE TABLE drafts (product TEXT PRIMARY KEY, body TEXT NOT NULL)';

  /// Since version 3.
  static const _settings =
      'CREATE TABLE settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)';

  /// The user agrees to one receiver, so another one needs a new answer.
  static const _photosGoTo = {'name': 'photos_go_to', 'value': 'anthropic'};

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
        version: 3,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id=1), body TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE saved_assessments (id TEXT PRIMARY KEY, body TEXT NOT NULL, saved_at TEXT NOT NULL)',
          );
          await db.execute(_drafts);
          await db.execute(_settings);
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) await db.execute(_drafts);
          await db.execute(_settings);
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

  /// Whether the user allowed photos to be sent to the AI service.
  Future<bool> sendsPhotos() async => (await db.query(
    'settings',
    where: 'name=? AND value=?',
    whereArgs: [..._photosGoTo.values],
  )).isNotEmpty;

  Future<void> allowPhotos(bool allowed) async {
    if (allowed) {
      await db.insert(
        'settings',
        _photosGoTo,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.delete(
        'settings',
        where: 'name=?',
        whereArgs: [_photosGoTo['name']],
      );
    }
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

  /// Unfinished ingredient lists by product, the one changed last at the end.
  Future<Map<String, Json>> drafts() async => {
    for (final row in await db.query('drafts', orderBy: 'rowid'))
      row['product'] as String: Json.from(jsonDecode(row['body'] as String)),
  };

  /// Keeps the unfinished list for [product]; null deletes it.
  Future<void> keepDraft(String product, Json? draft) async {
    if (draft == null) {
      await db.delete('drafts', where: 'product=?', whereArgs: [product]);
    } else {
      await db.insert('drafts', {
        'product': product,
        'body': jsonEncode(draft),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> clear() async {
    await db.transaction((tx) async {
      await tx.delete('profile');
      await tx.delete('saved_assessments');
      await tx.delete('drafts');
      await tx.delete('settings');
    });
  }

  Future<void> close() => db.close();
}

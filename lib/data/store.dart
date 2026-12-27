import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// SQLite persistence (offline-first). Whole app state is stored as a
/// versioned JSON document in a key/value table, plus an append-only
/// history table so intake records survive even if state shape changes.
class Store {
  Database? _db;
  final String? overridePath;
  Store({this.overridePath});

  Future<Database> get db async {
    if (_db != null) return _db!;
    final path = overridePath ?? p.join(await getDatabasesPath(), 'medtempo.db');
    _db = await openDatabase(path, version: 1, onCreate: (db, v) async {
      await db.execute(
          'CREATE TABLE kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await db.execute(
          'CREATE TABLE history(id INTEGER PRIMARY KEY AUTOINCREMENT, dose_id TEXT, date TEXT, med_id TEXT, name TEXT, time TEXT, status TEXT, at TEXT)');
    });
    return _db!;
  }

  Future<Map<String, dynamic>?> loadState() async {
    final rows = await (await db).query('kv', where: 'key = ?', whereArgs: ['state']);
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(jsonDecode(rows.first['value'] as String) as Map);
  }

  Future<void> saveState(Map<String, dynamic> state) async {
    await (await db).insert(
      'kv',
      {'key': 'state', 'value': jsonEncode(state)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> appendHistory(Map<String, dynamic> entry) async {
    await (await db).insert('history', {
      'dose_id': entry['doseId'],
      'date': entry['date'],
      'med_id': entry['medId'],
      'name': entry['name'],
      'time': entry['time'],
      'status': entry['status'],
      'at': entry['at'],
    });
  }

  Future<List<Map<String, dynamic>>> history() async {
    final rows = await (await db).query('history', orderBy: 'id DESC');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<void> wipe() async {
    final d = await db;
    await d.delete('kv');
    await d.delete('history');
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

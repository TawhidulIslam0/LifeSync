import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class LocalDb {
  static Database? _db;

  static Future<Database> get instance async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'lifesync_offline.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE records (
            domain TEXT NOT NULL,
            local_id TEXT NOT NULL,
            server_id TEXT,
            data_json TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            sync_status TEXT NOT NULL DEFAULT 'synced',
            conflict_json TEXT,
            deleted_local INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (domain, local_id)
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_records_server ON records (domain, server_id)',
        );

        await db.execute('''
          CREATE TABLE sync_outbox (
            op_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            local_id TEXT NOT NULL,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            body_json TEXT,
            attempt_count INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL DEFAULT 'pending',
            last_error TEXT,
            next_retry_at INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_outbox_status ON sync_outbox (status, next_retry_at, created_at)',
        );

        await db.execute('''
          CREATE TABLE sync_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  static Future<void> upsertRecord({
    required String domain,
    required String localId,
    String? serverId,
    required Map<String, dynamic> data,
    required String syncStatus,
    Map<String, dynamic>? conflict,
    bool deletedLocal = false,
  }) async {
    final db = await instance;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.insert(
      'records',
      {
        'domain': domain,
        'local_id': localId,
        'server_id': serverId,
        'data_json': jsonEncode(data),
        'updated_at': data['updated_at']?.toString() ?? nowIso,
        'sync_status': syncStatus,
        'conflict_json': conflict == null ? null : jsonEncode(conflict),
        'deleted_local': deletedLocal ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Map<String, dynamic> _decodeRow(Map<String, Object?> r) {
    final decoded = jsonDecode(r['data_json'] as String);
    final data = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
    data['_local_id'] = r['local_id'];
    data['_server_id'] = r['server_id'];
    data['_sync_status'] = r['sync_status'];
    data['_conflict'] = r['conflict_json'] == null
        ? null
        : jsonDecode(r['conflict_json'] as String);
    return data;
  }

  static Future<List<Map<String, dynamic>>> getRecords(
    String domain, {
    bool includeDeleted = false,
  }) async {
    final db = await instance;
    final rows = await db.query(
      'records',
      where: includeDeleted ? 'domain = ?' : 'domain = ? AND deleted_local = 0',
      whereArgs: [domain],
    );
    return rows.map(_decodeRow).toList();
  }

  static Future<Map<String, dynamic>?> findRecordById(
    String domain,
    String id,
  ) async {
    final db = await instance;
    final rows = await db.query(
      'records',
      where: 'domain = ? AND (local_id = ? OR server_id = ?)',
      whereArgs: [domain, id, id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _decodeRow(rows.first);
  }

  static Future<void> remapServerId({
    required String domain,
    required String localId,
    required String serverId,
    required String currentOpId,
    required Map<String, dynamic> serverData,
  }) async {
    final db = await instance;
    await db.transaction((txn) async {
      final laterOps = await txn.query(
        'sync_outbox',
        where: 'domain = ? AND local_id = ? AND op_id != ?',
        whereArgs: [domain, localId, currentOpId],
      );

      var merged = Map<String, dynamic>.from(serverData);
      // If more edits are still queued, keep the newer local values.
      if (laterOps.isNotEmpty) {
        final rows = await txn.query(
          'records',
          columns: ['data_json'],
          where: 'domain = ? AND local_id = ?',
          whereArgs: [domain, localId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          merged.addAll(
            Map<String, dynamic>.from(
              jsonDecode(rows.first['data_json'] as String) as Map,
            ),
          );
        }
      }
      merged['id'] = serverId;

      await txn.update(
        'records',
        {
          'server_id': serverId,
          'data_json': jsonEncode(merged),
          'sync_status': laterOps.isEmpty ? 'synced' : 'pending',
          'conflict_json': null,
        },
        where: 'domain = ? AND local_id = ?',
        whereArgs: [domain, localId],
      );

      for (final op in laterOps) {
        final path = (op['path'] as String).replaceAll(localId, serverId);
        await txn.update(
          'sync_outbox',
          {'path': path},
          where: 'op_id = ?',
          whereArgs: [op['op_id']],
        );
      }
    });
  }

  static Future<void> deleteRecord(String domain, String id) async {
    final db = await instance;
    await db.delete(
      'records',
      where: 'domain = ? AND (local_id = ? OR server_id = ?)',
      whereArgs: [domain, id, id],
    );
  }

  static Future<void> deleteOpsForRecord(String domain, String localId) async {
    final db = await instance;
    await db.delete(
      'sync_outbox',
      where: 'domain = ? AND local_id = ?',
      whereArgs: [domain, localId],
    );
  }

  static Future<void> enqueueOp({
    required String opId,
    required String domain,
    required String localId,
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final db = await instance;
    await db.insert(
      'sync_outbox',
      {
        'op_id': opId,
        'domain': domain,
        'local_id': localId,
        'method': method,
        'path': path,
        'body_json': body == null ? null : jsonEncode(body),
        'attempt_count': 0,
        'status': 'pending',
        'last_error': null,
        'next_retry_at': 0,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<List<Map<String, Object?>>> dueOutboxOps() async {
    final db = await instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.query(
      'sync_outbox',
      where: "status IN ('pending', 'failed') AND next_retry_at <= ?",
      whereArgs: [now],
      orderBy: 'created_at ASC',
    );
  }

  static Future<void> markOutboxSynced(String opId) async {
    final db = await instance;
    await db.delete('sync_outbox', where: 'op_id = ?', whereArgs: [opId]);
  }

  static Future<void> markOutboxFailed(
    String opId,
    int attempts,
    String error, {
    bool isConflict = false,
  }) async {
    final db = await instance;
    final clampedAttempts = attempts.clamp(1, 6).toInt();
    final delaySec = (1 << clampedAttempts).clamp(2, 60).toInt();
    final nextRetry =
        DateTime.now().millisecondsSinceEpoch + (delaySec * 1000);
    await db.update(
      'sync_outbox',
      {
        'attempt_count': attempts,
        'status': isConflict ? 'conflict' : 'failed',
        'last_error': error,
        'next_retry_at': isConflict ? 0 : nextRetry,
      },
      where: 'op_id = ?',
      whereArgs: [opId],
    );
  }

  static Future<void> retryAllConflicts() async {
    final db = await instance;
    await db.update(
      'sync_outbox',
      {
        'status': 'pending',
        'next_retry_at': 0,
        'last_error': null,
      },
      where: "status IN ('failed', 'conflict')",
    );
  }

  static Future<int> pendingCount() async {
    final db = await instance;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM sync_outbox WHERE status != 'synced'",
    );
    final raw = rows.first['c'];
    if (raw is int) return raw;
    return int.tryParse(raw?.toString() ?? '0') ?? 0;
  }

  static Future<bool> hasPendingForRecord(String domain, String localId) async {
    final db = await instance;
    final rows = await db.query(
      'sync_outbox',
      columns: ['op_id'],
      where: 'domain = ? AND local_id = ?',
      whereArgs: [domain, localId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  static Future<void> setMeta(String key, String value) async {
    final db = await instance;
    await db.insert(
      'sync_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<String?> getMeta(String key) async {
    final db = await instance;
    final rows = await db.query(
      'sync_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }
}
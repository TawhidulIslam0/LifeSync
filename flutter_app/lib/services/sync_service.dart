import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'local_db.dart';

class SyncStatusSnapshot {
  const SyncStatusSnapshot({
    required this.isOnline,
    required this.isSyncing,
    required this.pendingCount,
    this.lastError,
  });

  final bool isOnline;
  final bool isSyncing;
  final int pendingCount;
  final String? lastError;

  static const initial = SyncStatusSnapshot(
    isOnline: true,
    isSyncing: false,
    pendingCount: 0,
  );
}

class SyncService {
  static final ValueNotifier<SyncStatusSnapshot> status =
      ValueNotifier<SyncStatusSnapshot>(SyncStatusSnapshot.initial);

  static StreamSubscription<List<ConnectivityResult>>? _connSub;
  static bool _running = false;

  static Future<void> init() async {
    await refreshPendingCount();
    final results = await Connectivity().checkConnectivity();
    _setOnline(_resultsOnline(results));

    _connSub?.cancel();
    _connSub = Connectivity().onConnectivityChanged.listen((results) async {
      final online = _resultsOnline(results);
      _setOnline(online);
      if (online) {
        await syncNow();
      }
    });
  }

  static void dispose() {
    _connSub?.cancel();
    _connSub = null;
  }

  static bool _resultsOnline(List<ConnectivityResult> results) {
    return results.any((r) => r != ConnectivityResult.none);
  }

  static void _setOnline(bool online) {
    status.value = SyncStatusSnapshot(
      isOnline: online,
      isSyncing: status.value.isSyncing,
      pendingCount: status.value.pendingCount,
      lastError: status.value.lastError,
    );
  }

  static Future<void> refreshPendingCount() async {
    final count = await LocalDb.pendingCount();
    status.value = SyncStatusSnapshot(
      isOnline: status.value.isOnline,
      isSyncing: status.value.isSyncing,
      pendingCount: count,
      lastError: status.value.lastError,
    );
  }

  static Future<void> retryFailed() async {
    await LocalDb.retryAllConflicts();
    await syncNow();
  }

  static Future<void> syncNow({bool pullRemote = true}) async {
    if (_running) return;
    _running = true;

    final currentPending = await LocalDb.pendingCount();
    status.value = SyncStatusSnapshot(
      isOnline: status.value.isOnline,
      isSyncing: true,
      pendingCount: currentPending,
    );

    String? lastError;

    try {
      final ops = await LocalDb.dueOutboxOps();
      for (final op in ops) {
        final opId = op['op_id'] as String;
        final domain = op['domain'] as String;
        final localId = op['local_id'] as String;
        final method = op['method'] as String;
        final path = op['path'] as String;
        final attempts = (op['attempt_count'] as int? ?? 0) + 1;

        Map<String, dynamic>? body;
        if (op['body_json'] != null) {
          body = Map<String, dynamic>.from(
            jsonDecode(op['body_json'] as String) as Map,
          );
          body['client_op_id'] = opId;
        }

        try {
          final res = await ApiService.request(
            path,
            method: method,
            body: body,
            extraHeaders: {'X-Idempotency-Key': opId},
          );

          if (method == 'DELETE') {
            await LocalDb.deleteRecord(domain, localId);
          } else if (res is Map) {
            final map = Map<String, dynamic>.from(res);
            final record = map['task'] is Map
                ? Map<String, dynamic>.from(map['task'] as Map)
                : map;
            final serverId = record['id']?.toString() ?? localId;
            await LocalDb.remapServerId(
              domain: domain,
              localId: localId,
              serverId: serverId,
              serverData: record, currentOpId: '',
            );

            // If completing a recurring task spawned next_occurrence, cache it locally.
            if (domain == 'tasks' && map['next_occurrence'] is Map) {
              final next = Map<String, dynamic>.from(
                map['next_occurrence'] as Map,
              );
              final nextId = next['id']?.toString();
              if (nextId != null) {
                await LocalDb.upsertRecord(
                  domain: 'tasks',
                  localId: nextId,
                  serverId: nextId,
                  data: next,
                  syncStatus: 'synced',
                );
              }
            }
          }

          await LocalDb.markOutboxSynced(opId);
          _setOnline(true);
        } on ApiException catch (e) {
          if (e.statusCode == 409) {
            // Keep local data safe and flag conflict for user visibility/retry.
            final existing = await LocalDb.findRecordById(domain, localId);
            if (existing != null) {
              await LocalDb.upsertRecord(
                domain: domain,
                localId: localId,
                serverId: existing['_server_id']?.toString(),
                data: existing,
                syncStatus: 'conflict',
                conflict: {'message': e.message, 'op_id': opId},
              );
            }
            await LocalDb.markOutboxFailed(
              opId,
              attempts,
              e.message,
              isConflict: true,
            );
            lastError = 'Sync conflict on $domain';
          } else if (e.statusCode == null || (e.statusCode! >= 500)) {
            _setOnline(false);
            await LocalDb.markOutboxFailed(opId, attempts, e.message);
            lastError = e.message;
            break;
          } else {
            await LocalDb.markOutboxFailed(opId, attempts, e.message);
            lastError = e.message;
          }
        }
      }

      if (pullRemote && status.value.isOnline) {
        await _pullDomain('tasks', '/tasks');
        await _pullDomain('habits', '/habits');
        await _pullDomain('expenses', '/expenses');
        await _pullDomain('shopping', '/shopping');
        await _pullDomain('notes', '/notes');
        await LocalDb.setMeta(
          'last_synced_at',
          DateTime.now().toUtc().toIso8601String(),
        );
      }
    } finally {
      final remaining = await LocalDb.pendingCount();
      _running = false;
      status.value = SyncStatusSnapshot(
        isOnline: status.value.isOnline,
        isSyncing: false,
        pendingCount: remaining,
        lastError: lastError,
      );
    }
  }

  static Future<void> _pullDomain(String domain, String endpoint) async {
    try {
      final res = await ApiService.request(endpoint, extraHeaders: {});
      if (res is! List) return;

      for (final raw in res) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final serverId = item['id']?.toString();
        if (serverId == null) continue;

        final local = await LocalDb.findRecordById(domain, serverId);
        final localId = local?['_local_id']?.toString() ?? serverId;
        final pending = await LocalDb.hasPendingForRecord(domain, localId);
        if (pending) continue; // Never clobber unpushed local edits.

        await LocalDb.upsertRecord(
          domain: domain,
          localId: localId,
          serverId: serverId,
          data: item,
          syncStatus: 'synced',
        );
      }
    } on ApiException {
      // Offline or transient error: local SQLite cache remains intact.
    }
  }
}

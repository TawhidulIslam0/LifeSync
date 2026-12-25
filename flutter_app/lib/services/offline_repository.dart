import 'package:uuid/uuid.dart';
import 'local_db.dart';
import 'sync_service.dart';

class OfflineRepository {
  static const _uuid = Uuid();

  static Future<List<Map<String, dynamic>>> list(
    String domain,
    String endpoint, {
    bool syncRemote = true,
  }) async {
    if (syncRemote) {
      await SyncService.syncNow(pullRemote: true);
    }
    return LocalDb.getRecords(domain);
  }

  static Future<Map<String, dynamic>> create({
    required String domain,
    required String endpoint,
    required Map<String, dynamic> payload,
  }) async {
    final localId = 'local_${_uuid.v4()}';
    final opId = _uuid.v4();
    final optimistic = Map<String, dynamic>.from(payload)
      ..['id'] = localId
      ..['updated_at'] = DateTime.now().toUtc().toIso8601String();

    await LocalDb.upsertRecord(
      domain: domain,
      localId: localId,
      data: optimistic,
      syncStatus: 'pending',
    );
    await LocalDb.enqueueOp(
      opId: opId,
      domain: domain,
      localId: localId,
      method: 'POST',
      path: endpoint,
      body: payload,
    );
    await SyncService.refreshPendingCount();
    unawaitedSync();

    final result = Map<String, dynamic>.from(optimistic);
    result['_local_id'] = localId;
    result['_sync_status'] = 'pending';
    return result;
  }

  static Future<Map<String, dynamic>> patch({
    required String domain,
    required String basePath,
    required String id,
    required Map<String, dynamic> changes,
  }) async {
    final existing = await LocalDb.findRecordById(domain, id);
    final localId = existing?['_local_id']?.toString() ?? id;
    final serverId = existing?['_server_id']?.toString();
    final targetId =
        (serverId != null && serverId.isNotEmpty) ? serverId : localId;
    final opId = _uuid.v4();

    final merged = <String, dynamic>{
      ...?existing,
      ...changes,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    merged.remove('_local_id');
    merged.remove('_server_id');
    merged.remove('_sync_status');
    merged.remove('_conflict');

    await LocalDb.upsertRecord(
      domain: domain,
      localId: localId,
      serverId: serverId,
      data: merged,
      syncStatus: 'pending',
    );
    await LocalDb.enqueueOp(
      opId: opId,
      domain: domain,
      localId: localId,
      method: 'PATCH',
      path: '$basePath/$targetId',
      body: changes,
    );
    await SyncService.refreshPendingCount();
    unawaitedSync();

    final result = Map<String, dynamic>.from(merged);
    result['_local_id'] = localId;
    result['_sync_status'] = 'pending';
    return result;
  }

  static Future<void> checkInHabit(String habitId) async {
    final existing = await LocalDb.findRecordById('habits', habitId);
    if (existing != null) {
      final weekCount =
          int.tryParse(existing['completed_this_week']?.toString() ?? '0') ?? 0;
      await patch(
        domain: 'habits',
        basePath: '/habits',
        id: habitId,
        changes: {
          'done_today': true,
          'completed_this_week': weekCount + 1,
        },
      );
      return;
    }
    final opId = _uuid.v4();
    await LocalDb.enqueueOp(
      opId: opId,
      domain: 'habits',
      localId: habitId,
      method: 'POST',
      path: '/habits/$habitId/check-in',
      body: const <String, dynamic>{},
    );
    await SyncService.refreshPendingCount();
    unawaitedSync();
  }

  static Future<void> delete({
    required String domain,
    required String basePath,
    required String id,
  }) async {
    final existing = await LocalDb.findRecordById(domain, id);
    final localId = existing?['_local_id']?.toString() ?? id;
    final serverId = existing?['_server_id']?.toString();

    await LocalDb.deleteRecord(domain, localId);
    if (serverId != null && serverId.isNotEmpty) {
      await LocalDb.enqueueOp(
        opId: _uuid.v4(),
        domain: domain,
        localId: localId,
        method: 'DELETE',
        path: '$basePath/$serverId',
      );
    } else {
      // Never reached the server: drop its queued create and edits.
      await LocalDb.deleteOpsForRecord(domain, localId);
    }
    await SyncService.refreshPendingCount();
    unawaitedSync();
  }

  static void unawaitedSync() {
    Future.microtask(() => SyncService.syncNow(pullRemote: false));
  }

  static Future<void> update({required String domain, required String basePath, required String id, required Map<String, dynamic> payload}) async {}
}
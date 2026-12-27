import 'dart:convert';

import 'package:share_plus/share_plus.dart';

import 'local_db.dart';
import 'sync_service.dart';

class BackupService {
  static const _domains = [
    'tasks',
    'habits',
    'habit_checkins',
    'expenses',
    'shopping',
    'notes',
    'reminders',
    'app_settings',
  ];

  static Future<void> shareBackup() async {
    await SyncService.syncNow(pullRemote: true);
    final records = <String, List<Map<String, dynamic>>>{};
    for (final domain in _domains) {
      final rows = await LocalDb.getRecords(domain, includeDeleted: true);
      records[domain] = rows
          .map(
            (row) => Map.fromEntries(
              row.entries.where((entry) => !entry.key.startsWith('_')),
            ),
          )
          .toList();
    }

    final backup = <String, dynamic>{
      'format': 'lifesync-backup',
      'version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'records': records,
    };
    final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      ':',
      '-',
    );
    final fileName = 'lifesync-backup-$timestamp.json';
    final contents = const JsonEncoder.withIndent('  ').convert(backup);

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(contents),
            mimeType: 'application/json',
            name: fileName,
          ),
        ],
        subject: 'LifeSync data backup',
        text: 'LifeSync data backup. Keep this file somewhere safe.',
      ),
    );
  }
}

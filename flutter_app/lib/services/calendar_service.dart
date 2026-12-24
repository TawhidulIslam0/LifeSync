// ignore_for_file: avoid_types_as_parameter_names, non_constant_identifier_names

import 'package:flutter/material.dart';

import '../models/calendar_entry.dart';
import 'local_db.dart';

class CalendarService {
  static const Map<String, int> categoryColors = {
    'task': 0xFF2563EB,      // Blue
    'recurring': 0xFF4F46E5, // Indigo
    'habit': 0xFF16A34A,     // Green
    'reminder': 0xFFD97706,  // Amber
    'deadline': 0xFFDC2626,  // Red
    'event': 0xFF9333EA,     // Purple
  };

  Future<List<CalendarEntry>> getEntriesForRange({
    required DateTime start,
    required DateTime end,
    Set<String>? categories,
  }) async {
    final rangeStart = DateTime(start.year, start.month, start.day);
    final rangeEnd = DateTime(end.year, end.month, end.day, 23, 59, 59);

    final results = <CalendarEntry>[];

    // 1. Tasks & recurring tasks from records(domain = 'tasks')
    final taskRows = await _safeGetRecords('tasks');
    for (final row in taskRows) {
      if (row['deleted_at'] != null || row['deleted'] == true) continue;

      final id = (row['id'] ?? row['_server_id'] ?? row['_local_id'] ?? '')
          .toString();
      if (id.isEmpty) continue;

      final title = (row['title'] ?? 'Untitled Task').toString();
      final notes = (row['notes'] ?? row['description'])?.toString();
      final isCompleted = _toBool(row['completed'] ?? row['is_completed']);
      final dueRaw = row['due_date'] ?? row['due_at'] ?? row['date'];
      final recurrence =
          (row['recurrence_rule'] ?? row['recurrence'] ?? row['repeat'])
              ?.toString();

      final baseDate = _parseDate(dueRaw);
      if (baseDate == null) continue;

      if (recurrence != null && recurrence.isNotEmpty) {
        final occurrences = _expandRecurrence(
          startDate: baseDate,
          rule: recurrence,
          rangeStart: rangeStart,
          rangeEnd: rangeEnd,
        );
        for (final occ in occurrences) {
          results.add(
            CalendarEntry(
              id: 'rec_${id}_${_dateKey(occ)}',
              sourceId: id,
              type: CalendarEntryType.recurringTask,
              title: title,
              subtitle: notes,
              startAt: occ,
              isAllDay: true,
              isCompleted: isCompleted,
              category: 'recurring',
              colorValue: categoryColors['recurring']!,
              recurrenceRule: recurrence,
            ),
          );
        }
      } else if (_inRange(baseDate, rangeStart, rangeEnd)) {
        final isDeadline = _toBool(row['is_deadline']);
        final category = isDeadline ? 'deadline' : 'task';
        results.add(
          CalendarEntry(
            id: 'task_$id',
            sourceId: id,
            type: CalendarEntryType.task,
            title: title,
            subtitle: notes,
            startAt: baseDate,
            isAllDay: true,
            isCompleted: isCompleted,
            category: category,
            colorValue: categoryColors[category]!,
          ),
        );
      }
    }

    // 2. Habits & daily check-ins from records(domain = 'habits' / 'habit_checkins')
    final habitRows = await _safeGetRecords('habits');
    final checkinRows = await _safeGetRecords('habit_checkins');
    final completedKeys = <String>{};

    for (final c in checkinRows) {
      if (!_toBool(c['completed'] ?? true)) continue;
      final hId = (c['habit_id'] ?? c['source_id'] ?? '').toString();
      final day = (c['checkin_date'] ?? c['date'] ?? '').toString();
      if (hId.isNotEmpty && day.isNotEmpty) {
        completedKeys.add('${hId}_$day');
      }
    }

    for (var day = rangeStart;
        !day.isAfter(rangeEnd);
        day = day.add(const Duration(days: 1))) {
      final key = _dateKey(day);
      for (final h in habitRows) {
        if (h['deleted_at'] != null || h['deleted'] == true) continue;
        final hId = (h['id'] ?? h['_server_id'] ?? h['_local_id'] ?? '')
            .toString();
        if (hId.isEmpty) continue;

        final title = (h['title'] ?? h['name'] ?? 'Habit').toString();
        final scheduled = DateTime(day.year, day.month, day.day, 9, 0);

        final embeddedDates = h['completed_dates'];
        final checkedInEmbedded = embeddedDates is List &&
            embeddedDates.map((e) => e.toString()).contains(key);

        results.add(
          CalendarEntry(
            id: 'habit_${hId}_$key',
            sourceId: hId,
            type: CalendarEntryType.habit,
            title: title,
            subtitle: 'Habit check-in',
            startAt: scheduled,
            isCompleted:
                completedKeys.contains('${hId}_$key') || checkedInEmbedded,
            category: 'habit',
            colorValue: categoryColors['habit']!,
          ),
        );
      }
    }

    // 3. Optional reminders & events from records
    final reminderRows = await _safeGetRecords('reminders');
    for (final r in reminderRows) {
      final dt = _parseDate(r['remind_at'] ?? r['scheduled_at'] ?? r['due_at']);
      if (dt == null || !_inRange(dt, rangeStart, rangeEnd)) continue;
      final id = (r['id'] ?? r['_server_id'] ?? r['_local_id'] ?? '').toString();
      if (id.isEmpty) continue;

      results.add(
        CalendarEntry(
          id: 'rem_$id',
          sourceId: id,
          type: CalendarEntryType.reminder,
          title: (r['title'] ?? 'Reminder').toString(),
          subtitle: (r['body'] ?? r['notes'])?.toString(),
          startAt: dt,
          category: 'reminder',
          colorValue: categoryColors['reminder']!,
        ),
      );
    }

    final eventRows = await _safeGetRecords('events');
    for (final e in eventRows) {
      final startDt = _parseDate(e['start_at'] ?? e['date'] ?? e['start']);
      if (startDt == null || !_inRange(startDt, rangeStart, rangeEnd)) continue;
      final id = (e['id'] ?? e['_server_id'] ?? e['_local_id'] ?? '').toString();
      if (id.isEmpty) continue;

      results.add(
        CalendarEntry(
          id: 'evt_$id',
          sourceId: id,
          type: CalendarEntryType.event,
          title: (e['title'] ?? 'Event').toString(),
          subtitle: (e['notes'] ?? e['location'])?.toString(),
          startAt: startDt,
          endAt: _parseDate(e['end_at'] ?? e['end']),
          isAllDay: _toBool(e['is_all_day']),
          category: 'event',
          colorValue: categoryColors['event']!,
        ),
      );
    }

    results.sort((a, b) => a.startAt.compareTo(b.startAt));

    if (categories == null || categories.isEmpty) return results;
    return results.where((e) => categories.contains(e.category)).toList();
  }

  Future<List<Map<String, dynamic>>> _safeGetRecords(String domain) async {
    try {
      return await LocalDb.getRecords(domain);
    } catch (_) {
      return const [];
    }
  }

  bool _toBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final v = value.toLowerCase();
      return v == 'true' || v == '1';
    }
    return false;
  }

  DateTime? _parseDate(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    return DateTime.tryParse(raw.toString());
  }

  bool _inRange(DateTime d, DateTime start, DateTime end) =>
      !d.isBefore(start) && !d.isAfter(end);

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  List<DateTime> _expandRecurrence({
    required DateTime startDate,
    required String rule,
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final normalized = rule.toUpperCase();
    final isMonthly = normalized.contains('MONTHLY');
    final step = normalized.contains('WEEKLY')
        ? const Duration(days: 7)
        : const Duration(days: 1);

    DateTime advance(DateTime current) {
      if (isMonthly) {
        return DateTime(
          current.year,
          current.month + 1,
          current.day,
          current.hour,
          current.minute,
        );
      }
      return current.add(step);
    }

    var cursor = startDate;
    final out = <DateTime>[];
    var safety = 0;

    while (cursor.isBefore(rangeStart) && safety < 1000) {
      cursor = advance(cursor);
      safety++;
    }

    while (!cursor.isAfter(rangeEnd) && safety < 1500) {
      if (_inRange(cursor, rangeStart, rangeEnd)) out.add(cursor);
      cursor = advance(cursor);
      safety++;
    }
    return out;
  }

  IconData iconForCategory(String category) {
    switch (category) {
      case 'habit':
        return Icons.check_circle_outline;
      case 'reminder':
        return Icons.notifications_active_outlined;
      case 'deadline':
        return Icons.flag_outlined;
      case 'recurring':
        return Icons.repeat;
      case 'event':
        return Icons.event;
      default:
        return Icons.task_alt;
    }
  }
}
import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter/material.dart';

import '../models/calendar_entry.dart';

class CalendarExportService {
  static Future<void> exportToDeviceCalendar(
    BuildContext context,
    CalendarEntry entry,
  ) async {
    final start = entry.startAt;
    final end = entry.endAt ??
        (entry.isAllDay
            ? start.add(const Duration(days: 1))
            : start.add(const Duration(hours: 1)));

    final event = Event(
      title: entry.title,
      description: entry.subtitle ?? 'Exported from LifeSync',
      startDate: start,
      endDate: end,
      allDay: entry.isAllDay,
      recurrence: _mapRecurrence(entry.recurrenceRule),
    );

    try {
      final added = await Add2Calendar.addEvent2Cal(event);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added
                ? 'Opened device calendar for "${entry.title}".'
                : 'Could not open device calendar.',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Calendar export failed: $e')),
      );
    }
  }

  static Recurrence? _mapRecurrence(String? rule) {
    if (rule == null || rule.trim().isEmpty) return null;
    final upper = rule.toUpperCase();
    if (upper.contains('MONTHLY')) {
      return Recurrence(frequency: Frequency.monthly);
    }
    if (upper.contains('WEEKLY')) {
      return Recurrence(frequency: Frequency.weekly);
    }
    if (upper.contains('DAILY')) {
      return Recurrence(frequency: Frequency.daily);
    }
    return null;
  }
}
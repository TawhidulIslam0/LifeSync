enum CalendarEntryType { task, recurringTask, habit, reminder, event }

class CalendarEntry {
  final String id;              // e.g. 'task_<id>' or 'rec_<taskId>_<yyyyMMdd>'
  final String sourceId;        // original task/habit/event UUID
  final CalendarEntryType type;
  final String title;
  final String? subtitle;
  final DateTime startAt;
  final DateTime? endAt;
  final bool isAllDay;
  final bool isCompleted;
  final String category;        // 'task' | 'habit' | 'reminder' | 'deadline' | 'event'
  final int colorValue;         // ARGB int for color-coding
  final String? recurrenceRule; // e.g. RRULE string from backend/local_db

  const CalendarEntry({
    required this.id,
    required this.sourceId,
    required this.type,
    required this.title,
    this.subtitle,
    required this.startAt,
    this.endAt,
    this.isAllDay = false,
    this.isCompleted = false,
    required this.category,
    required this.colorValue,
    this.recurrenceRule,
  });

  CalendarEntry copyWith({
    String? id,
    String? sourceId,
    CalendarEntryType? type,
    String? title,
    String? subtitle,
    DateTime? startAt,
    DateTime? endAt,
    bool? isAllDay,
    bool? isCompleted,
    String? category,
    int? colorValue,
    String? recurrenceRule,
  }) {
    return CalendarEntry(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      type: type ?? this.type,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      startAt: startAt ?? this.startAt,
      endAt: endAt ?? this.endAt,
      isAllDay: isAllDay ?? this.isAllDay,
      isCompleted: isCompleted ?? this.isCompleted,
      category: category ?? this.category,
      colorValue: colorValue ?? this.colorValue,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
    );
  }
}
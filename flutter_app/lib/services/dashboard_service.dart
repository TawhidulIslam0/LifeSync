import 'local_db.dart';

typedef Record = Map<String, dynamic>;

/// Accepts bool, num or String ("true" / "1").
bool parseBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final v = value.toLowerCase();
    return v == 'true' || v == '1';
  }
  return false;
}

/// Accepts epoch milliseconds or ISO-8601 strings. Returns local time.
DateTime? parseDate(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
  return DateTime.tryParse(raw.toString())?.toLocal();
}

Object? taskDue(Record t) => t['due_date'] ?? t['due_at'] ?? t['date'];

Object? reminderTime(Record r) =>
    r['remind_at'] ?? r['scheduled_at'] ?? r['due_at'];

class DashboardActivityItem {
  final String title;
  final String subtitle;
  final String domain; // 'tasks' | 'habits' | 'expenses' | 'shopping'
  final DateTime timestamp;

  const DashboardActivityItem({
    required this.title,
    required this.subtitle,
    required this.domain,
    required this.timestamp,
  });
}

class DashboardSnapshot {
  final List<Record> todayTasks;
  final List<Record> overdueTasks;
  final List<Record> upcomingDeadlines;
  final List<Record> upcomingReminders;
  final int habitsCompletedToday;
  final int habitsTotal;
  final double dailyCompletionPct; // 0.0 - 1.0
  final List<int> weeklyCompletedByDay; // oldest first, last is today
  final double monthlyExpenseTotal;
  final Map<String, double> monthlyExpenseByCategory;
  final List<DashboardActivityItem> recentActivity;

  const DashboardSnapshot({
    required this.todayTasks,
    required this.overdueTasks,
    required this.upcomingDeadlines,
    required this.upcomingReminders,
    required this.habitsCompletedToday,
    required this.habitsTotal,
    required this.dailyCompletionPct,
    required this.weeklyCompletedByDay,
    required this.monthlyExpenseTotal,
    required this.monthlyExpenseByCategory,
    required this.recentActivity,
  });
}

class DashboardService {
  Future<DashboardSnapshot> loadSnapshot() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final deadlineLimit = DateTime(now.year, now.month, now.day + 14);
    final todayKey = _dateKey(today);

    final tasks = await _safeGet('tasks');
    final habits = await _safeGet('habits');
    final checkins = await _safeGet('habit_checkins');
    final expenses = await _safeGet('expenses');
    final reminders = await _safeGet('reminders');

    final todayTasks = <Record>[];
    final overdueTasks = <Record>[];
    final upcomingDeadlines = <Record>[];
    final weekly = List<int>.filled(7, 0);
    final activity = <DashboardActivityItem>[];

    void countInWeek(DateTime date) {
      // Compare calendar days in UTC so DST changes can't shift a bucket.
      final daysAgo = DateTime.utc(today.year, today.month, today.day)
          .difference(DateTime.utc(date.year, date.month, date.day))
          .inDays;
      if (daysAgo >= 0 && daysAgo < 7) weekly[6 - daysAgo]++;
    }

    var todayTasksCompleted = 0;

    for (final t in tasks) {
      if (_isDeleted(t)) continue;
      final done = parseBool(t['completed'] ?? t['is_completed']);
      final due = parseDate(taskDue(t));
      final updated = parseDate(t['updated_at'] ?? t['created_at']);

      if (due != null) {
        final dueDay = DateTime(due.year, due.month, due.day);
        if (dueDay == today) {
          todayTasks.add(t);
          if (done) todayTasksCompleted++;
        } else if (!done && dueDay.isBefore(today)) {
          overdueTasks.add(t);
        } else if (!done &&
            dueDay.isAfter(today) &&
            dueDay.isBefore(deadlineLimit)) {
          upcomingDeadlines.add(t);
        }
      }

      if (updated != null) {
        if (done) countInWeek(updated);
        activity.add(
          DashboardActivityItem(
            title: (t['title'] ?? 'Task').toString(),
            subtitle: done ? 'Completed task' : 'Updated task',
            domain: 'tasks',
            timestamp: updated,
          ),
        );
      }
    }

    upcomingDeadlines.sort(
      (a, b) => parseDate(taskDue(a))!.compareTo(parseDate(taskDue(b))!),
    );

    // Habits progress
    final completedHabitIdsToday = <String>{};
    for (final c in checkins) {
      if (_isDeleted(c) || !parseBool(c['completed'] ?? true)) continue;
      final date = parseDate(c['checkin_date'] ?? c['date']);
      if (date == null) continue;
      countInWeek(date);
      final habitId = (c['habit_id'] ?? c['source_id'] ?? '').toString();
      if (_dateKey(date) == todayKey && habitId.isNotEmpty) {
        completedHabitIdsToday.add(habitId);
      }
    }

    final activeHabits = habits.where((h) => !_isDeleted(h)).toList();
    var habitsCompletedToday = 0;
    for (final h in activeHabits) {
      // A check-in may reference any of the habit's ids.
      final ids = [h['id'], h['_server_id'], h['_local_id']]
          .where((id) => id != null)
          .map((id) => id.toString());
      final embedded = h['completed_dates'];
      final doneEmbedded = embedded is List &&
          embedded.any((e) => e.toString() == todayKey);
      if (doneEmbedded || ids.any(completedHabitIdsToday.contains)) {
        habitsCompletedToday++;
      }
    }

    // Daily completion (today's tasks + habits)
    final totalDaily = todayTasks.length + activeHabits.length;
    final doneDaily = todayTasksCompleted + habitsCompletedToday;

    // Monthly expense summary
    var monthlyTotal = 0.0;
    final monthlyByCategory = <String, double>{};
    for (final e in expenses) {
      if (_isDeleted(e)) continue;
      final date = parseDate(e['spent_at'] ?? e['date'] ?? e['created_at']);
      if (date == null || date.year != now.year || date.month != now.month) {
        continue;
      }
      final amount = double.tryParse('${e['amount'] ?? 0}') ?? 0.0;
      final category = (e['category'] ?? 'Other').toString();
      monthlyTotal += amount;
      monthlyByCategory[category] =
          (monthlyByCategory[category] ?? 0.0) + amount;

      activity.add(
        DashboardActivityItem(
          title: (e['title'] ?? e['description'] ?? 'Expense').toString(),
          subtitle: '$category • \$${amount.toStringAsFixed(2)}',
          domain: 'expenses',
          timestamp: date,
        ),
      );
    }

    // Upcoming reminders
    final upcomingReminders = reminders.where((r) {
      if (_isDeleted(r)) return false;
      final at = parseDate(reminderTime(r));
      return at != null && !at.isBefore(now);
    }).toList()
      ..sort(
        (a, b) => parseDate(reminderTime(a))!
            .compareTo(parseDate(reminderTime(b))!),
      );

    activity.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return DashboardSnapshot(
      todayTasks: todayTasks,
      overdueTasks: overdueTasks,
      upcomingDeadlines: upcomingDeadlines.take(4).toList(),
      upcomingReminders: upcomingReminders.take(4).toList(),
      habitsCompletedToday: habitsCompletedToday,
      habitsTotal: activeHabits.length,
      dailyCompletionPct: totalDaily == 0 ? 0.0 : doneDaily / totalDaily,
      weeklyCompletedByDay: weekly,
      monthlyExpenseTotal: monthlyTotal,
      monthlyExpenseByCategory: monthlyByCategory,
      recentActivity: activity.take(6).toList(),
    );
  }

  Future<List<Record>> _safeGet(String domain) async {
    try {
      return await LocalDb.getRecords(domain);
    } catch (_) {
      return <Record>[];
    }
  }

  bool _isDeleted(Record r) =>
      r['deleted_at'] != null || parseBool(r['deleted']);

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
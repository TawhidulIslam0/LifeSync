import 'local_db.dart';

class HabitStats {
  final String habitId;
  final String title;
  final String category;
  final String scheduleType; // 'daily' | 'weekly' | 'custom'
  final List<int> customWeekdays; // 1 = Mon .. 7 = Sun
  final int goalTarget; // e.g., 1 per day, or 5 times per week
  final String goalUnit; // 'times' | 'minutes' | 'pages'
  final String? reminderTime; // 'HH:mm'
  final int currentStreak; // days, or weeks for weekly habits
  final int longestStreak;
  final int missedDaysLast30; // missed weeks for weekly habits
  final double weeklyCompletionPct; // 0.0 - 1.0
  final double monthlyCompletionPct; // 0.0 - 1.0
  final Set<String> completedDates; // 'yyyy-MM-dd'
  final List<int> last7DaysDone; // 1 = done, 0 = not done

  const HabitStats({
    required this.habitId,
    required this.title,
    required this.category,
    required this.scheduleType,
    required this.customWeekdays,
    required this.goalTarget,
    required this.goalUnit,
    required this.reminderTime,
    required this.currentStreak,
    required this.longestStreak,
    required this.missedDaysLast30,
    required this.weeklyCompletionPct,
    required this.monthlyCompletionPct,
    required this.completedDates,
    required this.last7DaysDone,
  });
}

class HabitAnalyticsService {
  static const List<String> defaultCategories = [
    'Health',
    'Fitness',
    'Learning',
    'Mindfulness',
    'Productivity',
    'Finance',
    'Other',
  ];

  static bool isScheduled(
      DateTime day, String scheduleType, List<int> customWeekdays) {
    if (scheduleType == 'custom' && customWeekdays.isNotEmpty) {
      return customWeekdays.contains(day.weekday);
    }
    return true;
  }

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<List<HabitStats>> loadAllHabitStats() async {
    final habits = await _safeGet('habits');
    final checkins = await _safeGet('habit_checkins');

    final checkinsByHabit = <String, Set<String>>{};
    for (final c in checkins) {
      if (_isDeleted(c) || !_toBool(c['completed'] ?? true)) continue;
      final hId = (c['habit_id'] ?? c['source_id'] ?? '').toString();
      final day = _normalizeDay(c['checkin_date'] ?? c['date']);
      if (hId.isEmpty || day == null) continue;
      checkinsByHabit.putIfAbsent(hId, () => <String>{}).add(day);
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Calendar arithmetic, so DST changes can't skip or repeat a day.
    DateTime daysAgo(int i) =>
        DateTime(today.year, today.month, today.day - i);

    final results = <HabitStats>[];

    for (final h in habits) {
      if (_isDeleted(h)) continue;
      // Same priority as the screen: server id, id, local id.
      final ids = [h['_server_id'], h['id'], h['_local_id']]
          .map((v) => v?.toString() ?? '')
          .where((v) => v.isNotEmpty)
          .toList();
      if (ids.isEmpty) continue;

      final scheduleType =
          (h['schedule_type'] ?? 'daily').toString().toLowerCase();
      final weekdays = _parseWeekdays(h['custom_weekdays'] ?? h['weekdays']);
      final weekly = scheduleType == 'weekly';

      final completed = <String>{
        for (final id in ids) ...?checkinsByHabit[id],
      };
      final embedded = h['completed_dates'];
      if (embedded is List) {
        completed.addAll(embedded.map(_normalizeDay).whereType<String>());
      }

      bool done(int i) => completed.contains(dateKey(daysAgo(i)));
      bool scheduled(int i) =>
          isScheduled(daysAgo(i), scheduleType, weekdays);

      // How far back the habit existed (creation or first check-in).
      var age = 364;
      final created = DateTime.tryParse('${h['created_at']}')?.toLocal();
      if (created != null) {
        final createdKey = dateKey(created);
        final firstKey = completed.fold<String>(
            createdKey, (a, b) => b.compareTo(a) < 0 ? b : a);
        for (var i = 0; i < 365; i++) {
          if (dateKey(daysAgo(i)) == firstKey) {
            age = i;
            break;
          }
        }
      }

      // Each period is a scheduled day, or a Mon-Sun week for weekly habits.
      // Ordered newest first.
      final periods = <({int start, bool done})>[];
      if (weekly) {
        final thisMonday = today.weekday - 1;
        for (var start = thisMonday; start - 6 <= age; start += 7) {
          var hit = false;
          for (var i = start; i >= 0 && i > start - 7; i--) {
            hit = hit || done(i);
          }
          periods.add((start: start, done: hit));
        }
      } else {
        for (var i = 0; i <= age; i++) {
          if (scheduled(i)) periods.add((start: i, done: done(i)));
        }
      }

      // The current day or week is still open, so it can't break a streak.
      bool open(({int start, bool done}) p) =>
          weekly ? p.start < 7 : p.start == 0;

      var currentStreak = 0;
      for (final p in periods) {
        if (p.done) {
          currentStreak++;
        } else if (!open(p)) {
          break;
        }
      }

      var longestStreak = 0;
      var running = 0;
      for (final p in periods) {
        running = p.done ? running + 1 : (open(p) ? running : 0);
        if (running > longestStreak) longestStreak = running;
      }

      final recent = periods.where((p) => p.start < 30).toList();
      final monthDone = recent.where((p) => p.done).length;
      final missed = recent.where((p) => !p.done && !open(p)).length;

      var weekScheduled = 0;
      var weekDone = 0;
      final last7 = <int>[];
      for (var i = 6; i >= 0; i--) {
        final hit = done(i);
        last7.add(hit ? 1 : 0);
        if (i <= age && scheduled(i)) {
          weekScheduled++;
          if (hit) weekDone++;
        }
      }
      final double weeklyPct;
      if (weekly) {
        weeklyPct = periods.isNotEmpty && periods.first.done ? 1.0 : 0.0;
      } else {
        weeklyPct = weekScheduled == 0 ? 0.0 : weekDone / weekScheduled;
      }

      results.add(
        HabitStats(
          habitId: ids.first,
          title: (h['title'] ?? h['name'] ?? 'Habit').toString(),
          category: (h['category'] ?? 'Other').toString(),
          scheduleType: scheduleType,
          customWeekdays: weekdays,
          goalTarget: int.tryParse('${h['goal_target'] ?? 1}') ?? 1,
          goalUnit: (h['goal_unit'] ?? 'times').toString(),
          reminderTime: h['reminder_time']?.toString(),
          currentStreak: currentStreak,
          longestStreak: longestStreak,
          missedDaysLast30: missed,
          weeklyCompletionPct: weeklyPct,
          monthlyCompletionPct:
              recent.isEmpty ? 0.0 : monthDone / recent.length,
          completedDates: completed,
          last7DaysDone: last7,
        ),
      );
    }

    return results;
  }

  String? _normalizeDay(Object? raw) {
    final parsed = DateTime.tryParse('${raw ?? ''}');
    return parsed == null ? null : dateKey(parsed.toLocal());
  }

  List<int> _parseWeekdays(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => int.tryParse(e.toString()))
        .whereType<int>()
        .where((d) => d >= 1 && d <= 7)
        .toList();
  }

  Future<List<Map<String, dynamic>>> _safeGet(String domain) async {
    try {
      return await LocalDb.getRecords(domain);
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  bool _isDeleted(Map<String, dynamic> r) =>
      r['deleted_at'] != null || _toBool(r['deleted']);

  bool _toBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final v = value.toLowerCase();
      return v == 'true' || v == '1';
    }
    return false;
  }
}
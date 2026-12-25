import 'package:flutter/material.dart';
import '../services/habit_analytics_service.dart';
import '../services/notification_service.dart';
import '../services/offline_repository.dart';
import '../widgets/common.dart';
import '../widgets/sync_badge.dart';

class HabitsScreen extends StatefulWidget {
  const HabitsScreen({super.key});
  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> {
  final HabitAnalyticsService _analytics = HabitAnalyticsService();
  List<Map<String, dynamic>> _items = [];
  Map<String, HabitStats> _statsById = {};
  bool _loading = true;

  static const _weekdays = [
    (1, 'Mon'),
    (2, 'Tue'),
    (3, 'Wed'),
    (4, 'Thu'),
    (5, 'Fri'),
    (6, 'Sat'),
    (7, 'Sun'),
  ];

  static const _goalUnits = ['times', 'minutes', 'pages'];

  String _recordId(Map<String, dynamic> item) {
    for (final key in ['_server_id', 'id', '_local_id']) {
      final value = item[key]?.toString();
      if (value != null && value.isNotEmpty) return value;
    }
    return '';
  }

  // The local id never changes after syncing, so reminders can be cancelled.
  String _notificationKey(Map<String, dynamic> item) {
    return 'habit_${item['_local_id'] ?? item['id']}';
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('habits', '/habits');
      final statsList = await _analytics.loadAllHabitStats();
      if (!mounted) return;
      setState(() {
        _items = List<Map<String, dynamic>>.from(rows);
        _statsById = {for (final s in statsList) s.habitId: s};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMessage(context, e.toString());
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Cancels the main reminder and any per-weekday ones.
  Future<void> _cancelReminders(String key) async {
    await NotificationService.cancel(key);
    for (var d = 1; d <= 7; d++) {
      await NotificationService.cancel('${key}_$d');
    }
  }

  Future<void> _scheduleHabitReminder({
    required String key,
    required String id,
    required String habitName,
    required String repeat,
    required TimeOfDay time,
    required int weekday,
    required List<int> customWeekdays,
  }) async {
    await _cancelReminders(key);
    if (repeat == 'daily') {
      await NotificationService.scheduleDaily(
        idKey: key,
        categoryKey: 'lifesync_habits',
        title: 'Habit Reminder',
        body: 'Time for: $habitName',
        hour: time.hour,
        minute: time.minute,
        route: '/habits',
        entityId: id,
      );
    } else if (repeat == 'weekly') {
      await NotificationService.scheduleWeekly(
        idKey: key,
        categoryKey: 'lifesync_habits',
        title: 'Weekly Habit Reminder',
        body: 'Time for: $habitName',
        weekday: weekday,
        hour: time.hour,
        minute: time.minute,
        route: '/habits',
        entityId: id,
      );
    } else if (repeat == 'custom') {
      final days = customWeekdays.isEmpty ? [weekday] : customWeekdays;
      for (final d in days) {
        await NotificationService.scheduleWeekly(
          idKey: '${key}_$d',
          categoryKey: 'lifesync_habits',
          title: 'Habit Reminder',
          body: 'Time for: $habitName',
          weekday: d,
          hour: time.hour,
          minute: time.minute,
          route: '/habits',
          entityId: id,
        );
      }
    }
  }

  Widget _weekdayChips(List<int> selected, ValueChanged<List<int>> onChanged) {
    return Wrap(
      spacing: 4,
      children: _weekdays.map((d) {
        return FilterChip(
          label: Text(d.$2),
          selected: selected.contains(d.$1),
          onSelected: (on) => onChanged(
            on
                ? ([...selected, d.$1]..sort())
                : selected.where((x) => x != d.$1).toList(),
          ),
        );
      }).toList(),
    );
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final goalController = TextEditingController(text: '1');
    int target = 7;
    String category = HabitAnalyticsService.defaultCategories.first;
    String scheduleType = 'daily';
    String goalUnit = 'times';
    List<int> customWeekdays = [1, 3, 5];
    String repeat = 'daily';
    int weekday = DateTime.now().weekday;
    TimeOfDay reminderTime = const TimeOfDay(hour: 9, minute: 0);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Create a habit'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Habit name',
                      hintText: 'e.g. Walk for 20 minutes',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: HabitAnalyticsService.defaultCategories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setD(() => category = v ?? 'Other'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: scheduleType,
                    decoration: const InputDecoration(labelText: 'Schedule'),
                    items: const [
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(
                          value: 'custom', child: Text('Custom days')),
                    ],
                    onChanged: (v) => setD(() => scheduleType = v ?? 'daily'),
                  ),
                  if (scheduleType == 'custom') ...[
                    const SizedBox(height: 8),
                    _weekdayChips(
                      customWeekdays,
                      (days) => setD(() => customWeekdays = days),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: goalController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Goal'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: goalUnit,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: _goalUnits
                              .map((u) =>
                                  DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: (v) => setD(() => goalUnit = v ?? 'times'),
                        ),
                      ),
                    ],
                  ),
                  // Only daily habits need a separate weekly target.
                  if (scheduleType == 'daily') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: target,
                      decoration:
                          const InputDecoration(labelText: 'Target per week'),
                      items: List.generate(
                        7,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('${i + 1} days'),
                        ),
                      ),
                      onChanged: (v) => setD(() => target = v ?? 7),
                    ),
                  ],
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: repeat,
                    decoration: const InputDecoration(labelText: 'Reminder'),
                    items: const [
                      DropdownMenuItem(
                          value: 'none', child: Text('No reminder')),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(
                          value: 'custom', child: Text('Custom days')),
                    ],
                    onChanged: (v) => setD(() => repeat = v ?? 'none'),
                  ),
                  if (repeat == 'weekly') ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: weekday,
                      decoration:
                          const InputDecoration(labelText: 'Day of week'),
                      items: _weekdays
                          .map((d) => DropdownMenuItem(
                              value: d.$1, child: Text(d.$2)))
                          .toList(),
                      onChanged: (v) => setD(() => weekday = v ?? 1),
                    ),
                  ],
                  if (repeat == 'custom' && scheduleType != 'custom') ...[
                    const SizedBox(height: 8),
                    _weekdayChips(
                      customWeekdays,
                      (days) => setD(() => customWeekdays = days),
                    ),
                  ],
                  if (repeat != 'none')
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: reminderTime,
                        );
                        if (picked != null && ctx.mounted) {
                          setD(() => reminderTime = picked);
                        }
                      },
                      icon: const Icon(Icons.access_time),
                      label: Text('Time: ${reminderTime.format(ctx)}'),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    final habitName = name.text.trim();
    final goalTarget = int.tryParse(goalController.text.trim()) ?? 1;
    Future.delayed(const Duration(milliseconds: 400), () {
      name.dispose();
      goalController.dispose();
    });

    if (ok != true || habitName.isEmpty) return;

    final reminderStr = repeat == 'none'
        ? null
        : '${reminderTime.hour.toString().padLeft(2, '0')}:'
            '${reminderTime.minute.toString().padLeft(2, '0')}';
    final weeklyTarget = switch (scheduleType) {
      'weekly' => 1,
      'custom' when customWeekdays.isNotEmpty => customWeekdays.length,
      _ => target,
    };

    try {
      final created = await OfflineRepository.create(
        domain: 'habits',
        endpoint: '/habits',
        payload: <String, dynamic>{
          'name': habitName,
          'category': category,
          'schedule_type': scheduleType,
          'custom_weekdays': customWeekdays,
          'goal_target': goalTarget <= 0 ? 1 : goalTarget,
          'goal_unit': goalUnit,
          'reminder_time': reminderStr,
          'target_per_week': weeklyTarget,
          'completed_this_week': 0,
          'done_today': false,
        },
      );
      final id = _recordId(created);
      if (id.isNotEmpty) {
        await _scheduleHabitReminder(
          key: _notificationKey(created),
          id: id,
          habitName: habitName,
          repeat: repeat,
          time: reminderTime,
          weekday: weekday,
          customWeekdays: customWeekdays,
        );
      }
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _editReminder(Map<String, dynamic> item) async {
    final stats = _statsById[_recordId(item)];
    String repeat = stats?.scheduleType ?? 'daily';
    if (!const ['daily', 'weekly', 'custom'].contains(repeat)) repeat = 'daily';
    int weekday = DateTime.now().weekday;
    List<int> customWeekdays = stats?.customWeekdays.isNotEmpty == true
        ? List.of(stats!.customWeekdays)
        : [1, 3, 5];
    final parts = (item['reminder_time']?.toString() ?? '').split(':');
    TimeOfDay reminderTime = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 9,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Reminder: ${item['name'] ?? 'Habit'}'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: repeat,
                    decoration: const InputDecoration(labelText: 'Schedule'),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('Off')),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(
                          value: 'custom', child: Text('Custom days')),
                    ],
                    onChanged: (v) => setD(() => repeat = v ?? 'none'),
                  ),
                  if (repeat == 'weekly') ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: weekday,
                      decoration:
                          const InputDecoration(labelText: 'Day of week'),
                      items: _weekdays
                          .map((d) => DropdownMenuItem(
                              value: d.$1, child: Text(d.$2)))
                          .toList(),
                      onChanged: (v) => setD(() => weekday = v ?? 1),
                    ),
                  ],
                  if (repeat == 'custom') ...[
                    const SizedBox(height: 8),
                    _weekdayChips(
                      customWeekdays,
                      (days) => setD(() => customWeekdays = days),
                    ),
                  ],
                  if (repeat != 'none')
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: reminderTime,
                        );
                        if (picked != null && ctx.mounted) {
                          setD(() => reminderTime = picked);
                        }
                      },
                      icon: const Icon(Icons.access_time),
                      label: Text('Time: ${reminderTime.format(ctx)}'),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      await _scheduleHabitReminder(
        key: _notificationKey(item),
        id: _recordId(item),
        habitName: item['name']?.toString() ?? 'Habit',
        repeat: repeat,
        time: reminderTime,
        weekday: weekday,
        customWeekdays: customWeekdays,
      );
      if (mounted) {
        showMessage(
          context,
          repeat == 'none' ? 'Reminder turned off.' : 'Habit reminder saved.',
        );
      }
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  void _openHistorySheet(Map<String, dynamic> item, HabitStats? stats) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final completed = stats?.completedDates ?? const <String>{};
    final unit = stats?.scheduleType == 'weekly' ? 'w' : 'd';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item['name']?.toString() ?? 'Habit History',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text('Streak: ${stats?.currentStreak ?? 0}$unit'),
                Text('Best: ${stats?.longestStreak ?? 0}$unit'),
                Text('Missed (30d): ${stats?.missedDaysLast30 ?? 0}$unit'),
                Text(
                  'Weekly: ${((stats?.weeklyCompletionPct ?? 0) * 100).round()}%',
                ),
                Text(
                  'Monthly: ${((stats?.monthlyCompletionPct ?? 0) * 100).round()}%',
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Last 30 Days'),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 30,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 10,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemBuilder: (ctx, i) {
                final day =
                    DateTime(today.year, today.month, today.day - (29 - i));
                final done = completed
                    .contains(HabitAnalyticsService.dateKey(day));
                // Unscheduled days and weekly habits aren't shown as misses.
                final missed = day.isBefore(today) &&
                    stats?.scheduleType != 'weekly' &&
                    HabitAnalyticsService.isScheduled(
                      day,
                      stats?.scheduleType ?? 'daily',
                      stats?.customWeekdays ?? const [],
                    );
                final color = done
                    ? Colors.green
                    : missed
                        ? Colors.red.withValues(alpha: 0.25)
                        : Colors.grey.withValues(alpha: 0.2);
                return Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${day.day}',
                    style: const TextStyle(fontSize: 11),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _check(Map<String, dynamic> item) async {
    try {
      final id = _recordId(item);
      if (id.isEmpty) return;
      await OfflineRepository.checkInHabit(id);
      if (!mounted) return;
      await _load();
      if (mounted) showMessage(context, 'Habit checked in. Nice work!');
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    try {
      await OfflineRepository.delete(
        domain: 'habits',
        basePath: '/habits',
        id: _recordId(item),
      );
      await _cancelReminders(_notificationKey(item));
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Widget _habitCard(Map<String, dynamic> item) {
    final stats = _statsById[_recordId(item)];
    final now = DateTime.now();
    final todayKey = HabitAnalyticsService.dateKey(now);
    final mondayKey = HabitAnalyticsService.dateKey(
      DateTime(now.year, now.month, now.day - (now.weekday - 1)),
    );
    final done = item['done_today'] == true ||
        (stats?.completedDates.contains(todayKey) ?? false);

    final storedCount =
        int.tryParse('${item['completed_this_week'] ?? 0}') ?? 0;
    final localCount = stats?.completedDates
            .where((d) =>
                d.compareTo(mondayKey) >= 0 && d.compareTo(todayKey) <= 0)
            .length ??
        0;
    final count = localCount > storedCount ? localCount : storedCount;
    final target = int.tryParse('${item['target_per_week'] ?? 7}') ?? 7;
    final safeTarget = target <= 0 ? 1 : target;
    final progress = (count / safeTarget).clamp(0.0, 1.0).toDouble();

    final category =
        (item['category'] ?? stats?.category ?? 'Other').toString();
    final goalTarget = item['goal_target'] ?? stats?.goalTarget ?? 1;
    final goalUnit = item['goal_unit'] ?? stats?.goalUnit ?? 'times';
    final streak = stats?.currentStreak ?? 0;
    final unit = stats?.scheduleType == 'weekly' ? 'w' : 'd';
    final weekStrip = stats?.last7DaysDone ?? const [0, 0, 0, 0, 0, 0, 0];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openHistorySheet(item, stats),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item['name']?.toString() ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    SyncRecordBadge(
                      status: item['_sync_status']?.toString(),
                    ),
                    IconButton(
                      tooltip: 'Reminder',
                      onPressed: () => _editReminder(item),
                      icon: const Icon(Icons.notifications_outlined),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      onPressed: () => _delete(item),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(category),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('🔥 $streak$unit streak'),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Goal: $goalTarget $goalUnit'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '$count/$safeTarget this week',
                      style: TextStyle(
                        color: Colors.blueGrey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ...List.generate(7, (i) {
                      final hit = i < weekStrip.length && weekStrip[i] == 1;
                      return Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: hit ? Colors.green : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      onPressed: done ? null : () => _check(item),
                      icon: Icon(done ? Icons.check : Icons.done_all),
                      label: Text(done ? 'Done today' : 'Check in'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add),
          label: const Text('New habit'),
        ),
        body: _loading
            ? const LoadingView()
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                  children: _items.isEmpty
                      ? const [
                          EmptyState(
                            icon: Icons.flag_outlined,
                            title: 'Build a rhythm that sticks',
                            subtitle:
                                'Start with one small habit. Consistency matters more than perfection.',
                          ),
                        ]
                      : [
                          Text(
                            'Small actions, repeated often.',
                            style: TextStyle(color: Colors.blueGrey.shade600),
                          ),
                          const SizedBox(height: 12),
                          ..._items.map(_habitCard),
                        ],
                ),
              ),
      );
}
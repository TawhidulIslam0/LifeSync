import 'package:flutter/material.dart';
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
  List<Map<String, dynamic>> _items = [];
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

  String _recordId(Map<String, dynamic> item) {
    final serverId = item['_server_id']?.toString();
    if (serverId != null && serverId.isNotEmpty) return serverId;
    final id = item['id']?.toString();
    if (id != null && id.isNotEmpty) return id;
    return item['_local_id']?.toString() ?? '';
  }

  // The local id never changes after syncing, so reminders can be cancelled.
  String _notificationKey(Map<String, dynamic> item) {
    return 'habit_${item['_local_id'] ?? item['id']}';
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('habits', '/habits');
      if (!mounted) return;
      setState(() {
        _items = rows;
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

  Future<void> _scheduleHabitReminder({
    required String key,
    required String id,
    required String habitName,
    required String repeat,
    required TimeOfDay time,
    required int weekday,
  }) async {
    if (repeat == 'none') {
      await NotificationService.cancel(key);
      return;
    }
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
    }
  }

  Future<void> _add() async {
    final name = TextEditingController();
    int target = 7;
    String repeat = 'daily';
    int weekday = DateTime.now().weekday;
    TimeOfDay reminderTime = const TimeOfDay(hour: 9, minute: 0);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Create a habit'),
          content: SingleChildScrollView(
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: repeat,
                  decoration: const InputDecoration(labelText: 'Reminder'),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('No reminder')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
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
                        .map(
                          (d) => DropdownMenuItem(
                            value: d.$1,
                            child: Text(d.$2),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setD(() => weekday = v ?? 1),
                  ),
                ],
                if (repeat != 'none')
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: reminderTime,
                      );
                      if (picked != null) {
                        setD(() => reminderTime = picked);
                      }
                    },
                    icon: const Icon(Icons.access_time),
                    label: Text('Time: ${reminderTime.format(ctx)}'),
                  ),
              ],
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
    Future.delayed(const Duration(milliseconds: 400), name.dispose);

    if (ok != true || habitName.isEmpty) return;

    try {
      final created = await OfflineRepository.create(
        domain: 'habits',
        endpoint: '/habits',
        payload: <String, dynamic>{
          'name': habitName,
          'target_per_week': target,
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
        );
      }
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _editReminder(Map<String, dynamic> item) async {
    String repeat = 'daily';
    int weekday = DateTime.now().weekday;
    TimeOfDay reminderTime = const TimeOfDay(hour: 9, minute: 0);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Reminder: ${item['name'] ?? 'Habit'}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: repeat,
                decoration: const InputDecoration(labelText: 'Schedule'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('Off')),
                  DropdownMenuItem(value: 'daily', child: Text('Daily')),
                  DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                ],
                onChanged: (v) => setD(() => repeat = v ?? 'none'),
              ),
              if (repeat == 'weekly') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: weekday,
                  decoration: const InputDecoration(labelText: 'Day of week'),
                  items: _weekdays
                      .map(
                        (d) => DropdownMenuItem(
                          value: d.$1,
                          child: Text(d.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setD(() => weekday = v ?? 1),
                ),
              ],
              if (repeat != 'none')
                TextButton.icon(
                  onPressed: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: reminderTime,
                    );
                    if (picked != null) {
                      setD(() => reminderTime = picked);
                    }
                  },
                  icon: const Icon(Icons.access_time),
                  label: Text('Time: ${reminderTime.format(ctx)}'),
                ),
            ],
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
      await NotificationService.cancel(_notificationKey(item));
      await OfflineRepository.delete(
        domain: 'habits',
        basePath: '/habits',
        id: _recordId(item),
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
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
                child: _items.isEmpty
                    ? ListView(
                        children: const [
                          EmptyState(
                            icon: Icons.flag_outlined,
                            title: 'Build a rhythm that sticks',
                            subtitle:
                                'Start with one small habit. Consistency matters more than perfection.',
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                        children: [
                          Text(
                            'Small actions, repeated often.',
                            style: TextStyle(color: Colors.blueGrey.shade600),
                          ),
                          const SizedBox(height: 12),
                          ..._items.map((item) {
                            final done = item['done_today'] == true;
                            final count = int.tryParse(
                                  item['completed_this_week']?.toString() ??
                                      '0',
                                ) ??
                                0;
                            final target = int.tryParse(
                                  item['target_per_week']?.toString() ?? '7',
                                ) ??
                                7;
                            final safeTarget = target <= 0 ? 1 : target;
                            final progress =
                                (count / safeTarget).clamp(0.0, 1.0).toDouble();

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item['name']?.toString() ??
                                                        '',
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                ),
                                                SyncRecordBadge(
                                                  status: item['_sync_status']
                                                      ?.toString(),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Reminder',
                                            onPressed: () =>
                                                _editReminder(item),
                                            icon: const Icon(
                                              Icons.notifications_outlined,
                                            ),
                                          ),
                                          IconButton(
                                            onPressed: () => _delete(item),
                                            icon: const Icon(
                                                Icons.delete_outline),
                                          ),
                                        ],
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: LinearProgressIndicator(
                                              value: progress,
                                              minHeight: 7,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Text(
                                            '$count/$target this week',
                                            style: TextStyle(
                                              color: Colors.blueGrey.shade600,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: FilledButton.tonalIcon(
                                          onPressed:
                                              done ? null : () => _check(item),
                                          icon: Icon(
                                            done ? Icons.check : Icons.done_all,
                                          ),
                                          label: Text(
                                              done ? 'Done today' : 'Check in'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
              ),
      );
}
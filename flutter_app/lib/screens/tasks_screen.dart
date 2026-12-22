import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../widgets/common.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  String _formatDateShort(dynamic raw, {String fallback = 'No due date'}) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return fallback;
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  Future<void> _load() async {
    try {
      final res = await ApiService.request('/tasks');
      if (!mounted) return;
      _items = res is List
          ? res
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : [];
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _syncTaskNotification(Map<String, dynamic> task) async {
    final id = task['id']?.toString();
    if (id == null) return;
    final key = 'task_$id';
    if (task['completed'] == true) {
      await NotificationService.cancel(key);
      return;
    }
    final reminderRaw = task['reminder_at']?.toString();
    if (reminderRaw == null || reminderRaw.isEmpty) return;
    final dt = DateTime.tryParse(reminderRaw)?.toLocal();
    if (dt == null) return;
    final dueStr = _formatDateShort(task['due_date'], fallback: '');
    await NotificationService.scheduleReminder(
      idKey: key,
      categoryKey: 'lifesync_tasks',
      title: 'Task Reminder: ${task['title'] ?? 'Task'}',
      body: dueStr.isNotEmpty ? 'Due $dueStr' : 'Scheduled reminder',
      scheduledAt: dt,
      route: '/tasks',
      entityId: id,
    );
  }

  Future<void> _add() async {
    final title = TextEditingController();
    String priority = 'normal';
    String frequency = 'none';
    int customInterval = 1;
    DateTime? due;
    DateTime? endDate;
    int? reminderMinutesBefore = 30;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('New task'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'What needs doing?'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: const [
                    DropdownMenuItem(value: 'low', child: Text('Low')),
                    DropdownMenuItem(value: 'normal', child: Text('Normal')),
                    DropdownMenuItem(value: 'high', child: Text('High')),
                  ],
                  onChanged: (v) => setDialog(() => priority = v ?? 'normal'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: frequency,
                  decoration: const InputDecoration(labelText: 'Repeat'),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('Does not repeat')),
                    DropdownMenuItem(value: 'daily', child: Text('Every day')),
                    DropdownMenuItem(value: 'weekdays', child: Text('Every weekday')),
                    DropdownMenuItem(value: 'weekly', child: Text('Every week')),
                    DropdownMenuItem(value: 'biweekly', child: Text('Every two weeks')),
                    DropdownMenuItem(value: 'monthly', child: Text('Every month')),
                    DropdownMenuItem(value: 'yearly', child: Text('Every year')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom days')),
                  ],
                  onChanged: (v) => setDialog(() => frequency = v ?? 'none'),
                ),
                if (frequency == 'custom') ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: customInterval,
                    decoration: const InputDecoration(labelText: 'Repeat every N days'),
                    items: [2, 3, 4, 5, 10, 14, 21, 30]
                        .map((d) => DropdownMenuItem(value: d, child: Text('Every $d days')))
                        .toList(),
                    onChanged: (v) => setDialog(() => customInterval = v ?? 1),
                  ),
                ],
                TextButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      firstDate: DateTime.now().subtract(const Duration(days: 365)),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                      initialDate: due ?? DateTime.now(),
                    );
                    if (d != null) setDialog(() => due = d);
                  },
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    due == null ? 'Add due date' : DateFormat.yMMMd().format(due!),
                  ),
                ),
                if (frequency != 'none')
                  TextButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        firstDate: due ?? DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                        initialDate: endDate ??
                            (due ?? DateTime.now()).add(const Duration(days: 30)),
                      );
                      if (d != null) setDialog(() => endDate = d);
                    },
                    icon: const Icon(Icons.event_busy),
                    label: Text(
                      endDate == null
                          ? 'End date (optional)'
                          : 'Ends ${DateFormat.yMMMd().format(endDate!)}',
                    ),
                  ),
                DropdownButtonFormField<int?>(
                  initialValue: reminderMinutesBefore,
                  decoration: const InputDecoration(labelText: 'Reminder'),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('None')),
                    DropdownMenuItem(value: 0, child: Text('At due time')),
                    DropdownMenuItem(value: 30, child: Text('30 min before')),
                    DropdownMenuItem(value: 1440, child: Text('1 day before')),
                  ],
                  onChanged: (v) => setDialog(() => reminderMinutesBefore = v),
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
              child: const Text('Add task'),
            ),
          ],
        ),
      ),
    );

    final taskTitle = title.text.trim();
    title.dispose();
    if (ok != true || taskTitle.isEmpty) return;

    final dueIso = due == null ? null : DateFormat('yyyy-MM-dd').format(due!);
    final endIso = endDate == null ? null : DateFormat('yyyy-MM-dd').format(endDate!);
    final rule = frequency == 'none'
        ? null
        : {
            'enabled': true,
            'frequency': frequency,
            if (frequency == 'custom') ...{'interval': customInterval, 'unit': 'days'},
            if (dueIso != null) 'start_date': dueIso,
            if (endIso != null) 'end_date': endIso,
          };

    DateTime? reminderAt;
    if (due != null && reminderMinutesBefore != null) {
      reminderAt = DateTime(due!.year, due!.month, due!.day, 9, 0)
          .subtract(Duration(minutes: reminderMinutesBefore!));
    }

    try {
      final created = await ApiService.createTask({
        'title': taskTitle,
        'priority': priority,
        'due_date': dueIso,
        'recurrence_rule': rule,
        'reminder_minutes_before': reminderMinutesBefore,
        'reminder_at': reminderAt?.toUtc().toIso8601String(),
      });
      await _syncTaskNotification(created);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _toggle(Map<String, dynamic> item, bool value) async {
    try {
      final (task, next) = await ApiService.patchTask(
        item['id'].toString(),
        {'completed': value},
      );
      await _syncTaskNotification(task);
      if (next != null) {
        await _syncTaskNotification(next);
        if (mounted) {
          final nextDate =
              _formatDateShort(next['due_date'], fallback: 'next date');
          showMessage(context, 'Next occurrence scheduled for $nextDate.');
        }
      }
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _cancelRecurrence(Map<String, dynamic> item) async {
    try {
      await ApiService.patchTask(
        item['id'].toString(),
        {'recurrence_active': false, 'recurrence_rule': null},
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    try {
      await NotificationService.cancel('task_${item['id']}');
      await ApiService.request('/tasks/${item['id']}', method: 'DELETE');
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
          label: const Text('Add task'),
        ),
        body: _loading
            ? const LoadingView()
            : RefreshIndicator(
                onRefresh: _load,
                child: _items.isEmpty
                    ? ListView(
                        children: const [
                          EmptyState(
                            icon: Icons.checklist_rounded,
                            title: 'Your list is clear',
                            subtitle: 'Add your first task and make today easier.',
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                        children: [
                          Text(
                            '${_items.where((e) => e['completed'] != true).length} remaining · ${_items.length} total',
                            style: TextStyle(color: Colors.blueGrey.shade600),
                          ),
                          const SizedBox(height: 10),
                          ..._items.map((item) {
                            final done = item['completed'] == true;
                            final isRecurring =
                                item['recurrence_active'] == true &&
                                    item['recurrence_rule'] != null;
                            final dueStr = _formatDateShort(item['due_date']);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Card(
                                child: ListTile(
                                  leading: Checkbox(
                                    value: done,
                                    onChanged: (v) => _toggle(item, v ?? false),
                                  ),
                                  title: Text(
                                    item['title']?.toString() ?? '',
                                    style: TextStyle(
                                      decoration: done
                                          ? TextDecoration.lineThrough
                                          : null,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${(item['priority'] ?? 'normal').toString().toUpperCase()} · '
                                    '$dueStr'
                                    '${isRecurring ? ' · Recurring' : ''}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isRecurring)
                                        IconButton(
                                          tooltip: 'Cancel recurrence',
                                          onPressed: () =>
                                              _cancelRecurrence(item),
                                          icon: const Icon(
                                            Icons.repeat_one_outlined,
                                          ),
                                        ),
                                      IconButton(
                                        onPressed: () => _delete(item),
                                        icon: const Icon(Icons.delete_outline),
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
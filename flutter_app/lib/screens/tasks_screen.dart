import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/notification_service.dart';
import '../services/offline_repository.dart';
import '../widgets/common.dart';
import '../widgets/sync_badge.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  static const _weekdayLabels = [
    (0, 'Sun'),
    (1, 'Mon'),
    (2, 'Tue'),
    (3, 'Wed'),
    (4, 'Thu'),
    (5, 'Fri'),
    (6, 'Sat'),
  ];

  int? _parseNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  String _recordId(Map<String, dynamic> item) {
    return item['_server_id']?.toString() ??
        item['id']?.toString() ??
        item['_local_id']?.toString() ??
        '';
  }

  // The local id never changes after syncing, so reminders can be cancelled.
  String _notificationKey(Map<String, dynamic> item) {
    return 'task_${item['_local_id'] ?? item['id']}';
  }

  String _formatDateShort(dynamic raw, {String fallback = 'No due date'}) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return fallback;
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  Future<void> _load() async {
    try {
      _items = await OfflineRepository.list('tasks', '/tasks');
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
    final id = _recordId(task);
    if (id.isEmpty) return;
    final key = _notificationKey(task);
    if (task['completed'] == true) {
      await NotificationService.cancel(key);
      return;
    }
    final reminderRaw = task['reminder_at']?.toString();
    if (reminderRaw == null || reminderRaw.isEmpty) {
      await NotificationService.cancel(key);
      return;
    }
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

  String _describeRule(Map<String, dynamic>? rule) {
    if (rule == null) return '';
    final freq = rule['frequency']?.toString() ?? 'custom';
    switch (freq) {
      case 'daily':
        return 'Daily';
      case 'weekdays':
        return 'Weekdays';
      case 'weekly':
        return 'Weekly';
      case 'biweekly':
        return 'Every 2 wks';
      case 'monthly':
        return 'Monthly';
      case 'yearly':
        return 'Yearly';
      default:
        final interval = rule['interval'] ?? 1;
        final unit = rule['unit'] ?? 'days';
        return 'Every $interval $unit';
    }
  }

  Future<void> _openTaskEditor({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    // Read nullable values into locals so Dart can type-promote them.
    final rawRule = existing?['recurrence_rule'];
    final existingRule =
        rawRule is Map ? Map<String, dynamic>.from(rawRule) : null;

    final title =
        TextEditingController(text: existing?['title']?.toString() ?? '');
    String priority = existing?['priority']?.toString() ?? 'normal';
    String frequency = existingRule == null
        ? 'none'
        : (existingRule['frequency']?.toString() ?? 'custom');
    int customInterval = _parseNullableInt(existingRule?['interval']) ?? 1;
    String customUnit = existingRule?['unit']?.toString() ?? 'days';
    final rawDays = existingRule?['days_of_week'];
    final selectedDays = <int>{
      if (rawDays is List) ...rawDays.map(_parseNullableInt).whereType<int>(),
    };

    final rawDue = existing?['due_date'];
    DateTime? due =
        rawDue != null ? DateTime.tryParse(rawDue.toString()) : null;
    final rawEnd = existingRule?['end_date'];
    DateTime? endDate =
        rawEnd != null ? DateTime.tryParse(rawEnd.toString()) : null;

    int? reminderMinutesBefore = existing != null
        ? _parseNullableInt(existing['reminder_minutes_before'])
        : 30;
    TimeOfDay reminderTime = const TimeOfDay(hour: 9, minute: 0);
    final rawReminder = existing?['reminder_at'];
    if (rawReminder != null) {
      final parsedReminder =
          DateTime.tryParse(rawReminder.toString())?.toLocal();
      if (parsedReminder != null && due != null) {
        final baseAtDue = parsedReminder.add(
          Duration(minutes: reminderMinutesBefore ?? 0),
        );
        reminderTime = TimeOfDay.fromDateTime(baseAtDue);
      }
    }

    bool updateFutureRule = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text(isEdit ? 'Edit task' : 'New task'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: title,
                  autofocus: !isEdit,
                  decoration:
                      const InputDecoration(labelText: 'What needs doing?'),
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
                    DropdownMenuItem(
                        value: 'none', child: Text('Does not repeat')),
                    DropdownMenuItem(value: 'daily', child: Text('Every day')),
                    DropdownMenuItem(
                        value: 'weekdays', child: Text('Every weekday')),
                    DropdownMenuItem(value: 'weekly', child: Text('Every week')),
                    DropdownMenuItem(
                      value: 'biweekly',
                      child: Text('Every two weeks'),
                    ),
                    DropdownMenuItem(
                        value: 'monthly', child: Text('Every month')),
                    DropdownMenuItem(value: 'yearly', child: Text('Every year')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom')),
                  ],
                  onChanged: (v) => setDialog(() => frequency = v ?? 'none'),
                ),
                if (frequency == 'custom') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: TextFormField(
                          initialValue: customInterval.toString(),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Every'),
                          onChanged: (v) {
                            final n = int.tryParse(v.trim());
                            if (n != null && n >= 1 && n <= 365) {
                              customInterval = n;
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: customUnit,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: const [
                            DropdownMenuItem(value: 'days', child: Text('Days')),
                            DropdownMenuItem(
                                value: 'weeks', child: Text('Weeks')),
                            DropdownMenuItem(
                                value: 'months', child: Text('Months')),
                            DropdownMenuItem(
                                value: 'years', child: Text('Years')),
                          ],
                          onChanged: (v) =>
                              setDialog(() => customUnit = v ?? 'days'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    children: _weekdayLabels.map((d) {
                      final active = selectedDays.contains(d.$1);
                      return FilterChip(
                        label: Text(d.$2),
                        selected: active,
                        onSelected: (sel) => setDialog(() {
                          if (sel) {
                            selectedDays.add(d.$1);
                          } else {
                            selectedDays.remove(d.$1);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () async {
                          final now = DateTime.now();
                          var first = now.subtract(const Duration(days: 365));
                          // The picker crashes if initialDate < firstDate.
                          if (due != null && due!.isBefore(first)) first = due!;
                          final d = await showDatePicker(
                            context: ctx,
                            firstDate: first,
                            lastDate: now.add(const Duration(days: 3650)),
                            initialDate: due ?? now,
                          );
                          if (d != null) setDialog(() => due = d);
                        },
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                          due == null
                              ? 'Add due date'
                              : DateFormat.yMMMd().format(due!),
                        ),
                      ),
                    ),
                    if (due != null)
                      IconButton(
                        tooltip: 'Clear due date',
                        onPressed: () => setDialog(() => due = null),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                  ],
                ),
                if (frequency != 'none')
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () async {
                            final first = due ?? DateTime.now();
                            var initial = endDate ??
                                first.add(const Duration(days: 30));
                            if (initial.isBefore(first)) initial = first;
                            final d = await showDatePicker(
                              context: ctx,
                              firstDate: first,
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 3650)),
                              initialDate: initial,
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
                      ),
                      if (endDate != null)
                        IconButton(
                          tooltip: 'Clear end date',
                          onPressed: () => setDialog(() => endDate = null),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                DropdownButtonFormField<int?>(
                  initialValue: reminderMinutesBefore,
                  decoration: const InputDecoration(labelText: 'Reminder'),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('None')),
                    DropdownMenuItem(value: 0, child: Text('At due time')),
                    DropdownMenuItem(value: 15, child: Text('15 min before')),
                    DropdownMenuItem(value: 30, child: Text('30 min before')),
                    DropdownMenuItem(value: 60, child: Text('1 hour before')),
                    DropdownMenuItem(value: 1440, child: Text('1 day before')),
                  ],
                  onChanged: (v) => setDialog(() => reminderMinutesBefore = v),
                ),
                if (due != null && reminderMinutesBefore != null)
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: reminderTime,
                      );
                      if (picked != null) {
                        setDialog(() => reminderTime = picked);
                      }
                    },
                    icon: const Icon(Icons.access_time),
                    label: Text('Due time: ${reminderTime.format(ctx)}'),
                  ),
                if (isEdit && existingRule != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Keep schedule active'),
                    value: updateFutureRule && frequency != 'none',
                    onChanged: frequency == 'none'
                        ? null
                        : (v) => setDialog(() => updateFutureRule = v),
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
              child: Text(isEdit ? 'Save' : 'Add task'),
            ),
          ],
        ),
      ),
    );

    final taskTitle = title.text.trim();
    // Do not dispose immediately: the dialog is still animating closed.
    Future.delayed(const Duration(milliseconds: 400), title.dispose);
    if (ok != true || taskTitle.isEmpty) return;

    final dueIso = due == null ? null : DateFormat('yyyy-MM-dd').format(due!);
    final endIso =
        endDate == null ? null : DateFormat('yyyy-MM-dd').format(endDate!);
    final rule = frequency == 'none'
        ? null
        : {
            'enabled': true,
            'frequency': frequency,
            if (frequency == 'custom') ...{
              'interval': customInterval,
              'unit': customUnit,
              if (selectedDays.isNotEmpty)
                'days_of_week': (selectedDays.toList()..sort()),
            },
            if (dueIso != null) 'start_date': dueIso,
            if (endIso != null) 'end_date': endIso,
          };

    DateTime? reminderAt;
    if (due != null && reminderMinutesBefore != null) {
      reminderAt = DateTime(
        due!.year,
        due!.month,
        due!.day,
        reminderTime.hour,
        reminderTime.minute,
      ).subtract(Duration(minutes: reminderMinutesBefore!));
    }

    final payload = <String, dynamic>{
      'title': taskTitle,
      'priority': priority,
      'completed': existing?['completed'] == true,
      'due_date': dueIso,
      'recurrence_rule': rule,
      'recurrence_active': rule != null && updateFutureRule,
      'reminder_minutes_before': reminderMinutesBefore,
      'reminder_at': reminderAt?.toUtc().toIso8601String(),
    };

    try {
      final saved = !isEdit
          ? await OfflineRepository.create(
              domain: 'tasks',
              endpoint: '/tasks',
              payload: payload,
            )
          : await OfflineRepository.patch(
              domain: 'tasks',
              basePath: '/tasks',
              id: _recordId(existing),
              changes: payload,
            );
      await _syncTaskNotification(saved);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _toggle(Map<String, dynamic> item, bool value) async {
    try {
      final saved = await OfflineRepository.patch(
        domain: 'tasks',
        basePath: '/tasks',
        id: _recordId(item),
        changes: {'completed': value},
      );
      await _syncTaskNotification(saved);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _cancelRecurrence(Map<String, dynamic> item) async {
    try {
      await OfflineRepository.patch(
        domain: 'tasks',
        basePath: '/tasks',
        id: _recordId(item),
        changes: {'recurrence_active': false, 'recurrence_rule': null},
      );
      if (!mounted) return;
      await _load();
      if (mounted) showMessage(context, 'Recurring schedule stopped.');
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    try {
      await NotificationService.cancel(_notificationKey(item));
      await OfflineRepository.delete(
        domain: 'tasks',
        basePath: '/tasks',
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
          onPressed: () => _openTaskEditor(),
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
                            subtitle:
                                'Add your first task and make today easier.',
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
                            final ruleMap = item['recurrence_rule'] is Map
                                ? Map<String, dynamic>.from(
                                    item['recurrence_rule'] as Map,
                                  )
                                : null;
                            final isRecurring =
                                item['recurrence_active'] == true &&
                                    ruleMap != null;
                            final dueStr = _formatDateShort(item['due_date']);
                            final ruleLabel = _describeRule(ruleMap);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Card(
                                child: ListTile(
                                  onTap: () => _openTaskEditor(existing: item),
                                  leading: Checkbox(
                                    value: done,
                                    onChanged: (v) => _toggle(item, v ?? false),
                                  ),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item['title']?.toString() ?? '',
                                          style: TextStyle(
                                            decoration: done
                                                ? TextDecoration.lineThrough
                                                : null,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      SyncRecordBadge(
                                        status: item['_sync_status']?.toString(),
                                      ),
                                    ],
                                  ),
                                  subtitle: Text(
                                    '${(item['priority'] ?? 'normal').toString().toUpperCase()} · '
                                    '$dueStr'
                                    '${isRecurring ? ' · $ruleLabel' : ''}',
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
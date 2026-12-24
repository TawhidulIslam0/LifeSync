import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/notification_service.dart';
import '../services/offline_repository.dart';
import '../widgets/common.dart';
import '../widgets/sync_badge.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _summary = {};
  bool _loading = true;

  final NumberFormat _money = NumberFormat.simpleCurrency();

  static const List<String> _categories = [
    'Food',
    'Transport',
    'Shopping',
    'Bills',
    'Health',
    'Entertainment',
    'Other',
  ];

  String _recordId(Map<String, dynamic> item) {
    final serverId = item['_server_id']?.toString();
    if (serverId != null && serverId.isNotEmpty) return serverId;

    final id = item['id']?.toString();
    if (id != null && id.isNotEmpty) return id;

    return item['_local_id']?.toString() ?? '';
  }

  String _notificationKey(Map<String, dynamic> item) {
    final stableId = item['_local_id'] ?? item['_server_id'] ?? item['id'];
    return 'expense_$stableId';
  }

  String _formatDateShort(dynamic raw) {
    final value = raw?.toString() ?? '';
    if (value.isEmpty) return '';
    return value.length >= 10 ? value.substring(0, 10) : value;
  }

  double _parseAmount(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0;
  }

  Map<String, dynamic> _computeLocalSummary(
    List<Map<String, dynamic>> rows,
  ) {
    final now = DateTime.now();
    double total = 0;
    double thisMonth = 0;

    for (final row in rows) {
      final amount = _parseAmount(row['amount']);
      total += amount;

      final rawDate =
          row['spent_on'] ?? row['created_at'] ?? row['updated_at'];
      final date = rawDate == null
          ? null
          : DateTime.tryParse(rawDate.toString())?.toLocal();

      if (date != null && date.year == now.year && date.month == now.month) {
        thisMonth += amount;
      }
    }

    return {
      'total': total,
      'this_month': thisMonth,
    };
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('expenses', '/expenses');
      if (!mounted) return;

      setState(() {
        _items = rows;
        // Compute from the repository's local-first records. This keeps the
        // summary available offline and avoids direct ApiService calls.
        _summary = _computeLocalSummary(rows);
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

  Future<DateTime?> _pickReminderDateTime(
    BuildContext context, {
    DateTime? initial,
  }) async {
    final now = DateTime.now();
    final base = initial != null && initial.isAfter(now)
        ? initial
        : now.add(const Duration(days: 1));

    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );

    if (date == null || !context.mounted) return null;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return null;

    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _scheduleExpenseReminder({
    required String id,
    required String title,
    required double amount,
    required String category,
    required DateTime reminderAt,
  }) async {
    await NotificationService.scheduleReminder(
      idKey: 'expense_$id',
      categoryKey: 'lifesync_expenses',
      title: category == 'Bills' ? 'Bill Due Reminder' : 'Expense Reminder',
      body: '$title (${_money.format(amount)})',
      scheduledAt: reminderAt,
      route: '/expenses',
      entityId: id,
    );
  }

  Future<void> _add() async {
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    String category = 'Food';
    DateTime? reminderAt;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add an expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'What was it for?',
                  ),
                ),
                TextField(
                  controller: amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount',
                    prefixText: '\$',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: _categories
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setDialogState(() => category = value ?? 'Other');
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () async {
                          final picked = await _pickReminderDateTime(
                            dialogContext,
                            initial: reminderAt,
                          );
                          if (picked != null) {
                            setDialogState(() => reminderAt = picked);
                          }
                        },
                        icon: const Icon(Icons.notifications_outlined),
                        label: Text(
                          reminderAt == null
                              ? 'Set reminder'
                              : DateFormat('MMM d, h:mm a')
                                  .format(reminderAt!),
                        ),
                      ),
                    ),
                    if (reminderAt != null)
                      IconButton(
                        tooltip: 'Clear reminder',
                        onPressed: () {
                          setDialogState(() => reminderAt = null);
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final titleText = titleController.text.trim();
    final amountText = amountController.text.trim();
    final parsedAmount = double.tryParse(amountText);

    // Allow the dialog's closing animation to finish before disposing fields.
    Future.delayed(const Duration(milliseconds: 400), () {
      titleController.dispose();
      amountController.dispose();
    });

    if (ok != true) return;

    if (titleText.isEmpty ||
        parsedAmount == null ||
        !parsedAmount.isFinite ||
        parsedAmount <= 0) {
      if (mounted) {
        showMessage(context, 'Enter a description and a valid amount.');
      }
      return;
    }

    try {
      final created = await OfflineRepository.create(
        domain: 'expenses',
        endpoint: '/expenses',
        payload: <String, dynamic>{
          'title': titleText,
          'amount': parsedAmount,
          'category': category,
          'spent_on': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        },
      );

      final id = _recordId(created);
      if (reminderAt != null && id.isNotEmpty) {
        await _scheduleExpenseReminder(
          id: id,
          title: titleText,
          amount: parsedAmount,
          category: category,
          reminderAt: reminderAt!,
        );
      }

      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _editReminder(Map<String, dynamic> item) async {
    final id = _recordId(item);
    if (id.isEmpty) {
      showMessage(context, 'This expense does not have a valid ID yet.');
      return;
    }

    final amount = _parseAmount(item['amount']);
    final category = item['category']?.toString() ?? 'Other';
    final title = item['title']?.toString() ?? 'Expense';

    final picked = await _pickReminderDateTime(context);
    if (picked == null) return;

    try {
      await _scheduleExpenseReminder(
        id: id,
        title: title,
        amount: amount,
        category: category,
        reminderAt: picked,
      );

      if (mounted) {
        showMessage(
          context,
          'Reminder set for ${DateFormat('MMM d, h:mm a').format(picked)}.',
        );
      }
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = _recordId(item);
    if (id.isEmpty) return;

    try {
      await OfflineRepository.delete(
        domain: 'expenses',
        basePath: '/expenses',
        id: id,
      );
      await NotificationService.cancel(_notificationKey(item));

      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add expense'),
      ),
      body: _loading
          ? const LoadingView()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Spent this month',
                            style: TextStyle(
                              color: Colors.blueGrey.shade600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _money.format(
                              _parseAmount(_summary['this_month']),
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .headlineLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'All recorded spending: '
                            '${_money.format(_parseAmount(_summary['total']))}',
                            style: TextStyle(
                              color: Colors.blueGrey.shade500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const SectionTitle('Recent expenses'),
                  const SizedBox(height: 10),
                  if (_items.isEmpty)
                    const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No expenses recorded',
                      subtitle:
                          'Add purchases as they happen to understand where your money goes.',
                    )
                  else
                    ..._items.map((item) {
                      final amount = _parseAmount(item['amount']);
                      final category =
                          item['category']?.toString() ?? 'Other';
                      final date = _formatDateShort(item['spent_on']);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Icon(_expenseIcon(category)),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item['title']?.toString() ?? '',
                                    style: const TextStyle(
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
                              date.isEmpty ? category : '$category · $date',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _money.format(amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Set reminder',
                                  onPressed: () => _editReminder(item),
                                  icon: const Icon(
                                    Icons.notifications_outlined,
                                    size: 20,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete expense',
                                  onPressed: () => _delete(item),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 20,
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
}

IconData _expenseIcon(String category) => switch (category) {
      'Food' => Icons.restaurant_outlined,
      'Transport' => Icons.directions_car_outlined,
      'Shopping' => Icons.shopping_bag_outlined,
      'Bills' => Icons.receipt_long_outlined,
      'Health' => Icons.favorite_border,
      'Entertainment' => Icons.movie_outlined,
      _ => Icons.payments_outlined,
    };

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/expense_analytics_service.dart';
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
  final ExpenseAnalyticsService _analytics = ExpenseAnalyticsService();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _summary = {};
  ExpenseReport? _report;
  bool _loading = true;

  String _currency = 'USD';
  int _monthlyBudgetCents = 0;
  Map<String, int> _categoryBudgetsCents = {};

  String _filterCategory = 'All';
  bool _recurringOnly = false;
  bool _yearlyReport = false;
  String _searchQuery = '';

  static const List<String> _categories = [
    'Food',
    'Transport',
    'Shopping',
    'Bills',
    'Health',
    'Entertainment',
    'Other',
  ];

  static const List<String> _currencies = [
    'USD',
    'EUR',
    'GBP',
    'CAD',
    'BDT',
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

  int _parseCents(dynamic raw) {
    if (raw is int) return raw * 100;
    if (raw is num) return (raw.toDouble() * 100).round();

    final parsed = double.tryParse(raw?.toString() ?? '') ?? 0.0;
    return (parsed * 100).round();
  }

  String _formatMoneyCents(int cents) {
    final symbol =
        ExpenseAnalyticsService.currencySymbols[_currency] ?? '$_currency ';

    final fmt = NumberFormat.currency(
      symbol: symbol,
      decimalDigits: 2,
    );

    return fmt.format(cents / 100.0);
  }

  bool _isRecurringItem(Map<String, dynamic> row) {
    if (row['is_recurring'] == true) return true;

    final rec = (row['recurrence'] ?? 'none').toString().toLowerCase();
    return rec != 'none' && rec.isNotEmpty;
  }

  Map<String, dynamic> _computeLocalSummary(
    List<Map<String, dynamic>> rows,
  ) {
    final now = DateTime.now();

    int totalCents = 0;
    int thisMonthCents = 0;

    for (final row in rows) {
      if (row['deleted_at'] != null || row['deleted'] == true) {
        continue;
      }

      final cents = _parseCents(row['amount']);
      totalCents += cents;

      final rawDate =
          row['spent_on'] ?? row['spent_at'] ?? row['created_at'] ?? row['updated_at'];

      final date = rawDate == null
          ? null
          : DateTime.tryParse(rawDate.toString())?.toLocal();

      if (date != null &&
          date.year == now.year &&
          date.month == now.month) {
        thisMonthCents += cents;
      }
    }

    return {
      'total_cents': totalCents,
      'this_month_cents': thisMonthCents,
    };
  }

  Map<String, int> _parseCategoryBudgets(dynamic raw) {
    if (raw is! Map) return {};

    final out = <String, int>{};

    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final val = entry.value;

      if (val is int) {
        out[key] = val;
      } else if (val is num) {
        out[key] = val.round();
      } else {
        out[key] = int.tryParse(val?.toString() ?? '0') ?? 0;
      }
    }

    return out;
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('expenses', '/expenses');
      final config = await _analytics.loadBudgetConfig();

      final currency = (config['currency'] ?? 'USD').toString();

      final monthlyBudgetCents =
          int.tryParse('${config['monthly_budget_cents'] ?? 0}') ?? 0;

      final catBudgets =
          _parseCategoryBudgets(config['category_budgets_cents']);

      // Normalize the date field for the analytics service.
      // This screen stores dates in spent_on.
      final analyticsRows = rows.map((row) {
        return <String, dynamic>{
          ...row,
          'spent_at': row['spent_at'] ??
              row['spent_on'] ??
              row['date'] ??
              row['created_at'],
        };
      }).toList();

      final report = await _analytics.buildReport(
        expenses: analyticsRows,
        currency: currency,
        monthlyBudgetCents: monthlyBudgetCents,
        categoryBudgetsCents: catBudgets,
      );

      if (!mounted) return;

      setState(() {
        _items = rows;
        _currency = currency;
        _monthlyBudgetCents = monthlyBudgetCents;
        _categoryBudgetsCents = catBudgets;
        _report = report;

        // Use local-first repository data for offline summaries.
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

    return DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
  }

  Future<void> _scheduleExpenseReminder({
    required String id,
    required String title,
    required int amountCents,
    required String category,
    required DateTime reminderAt,
  }) async {
    await NotificationService.scheduleReminder(
      idKey: 'expense_$id',
      categoryKey: 'lifesync_expenses',
      title: category == 'Bills' ? 'Bill Due Reminder' : 'Expense Reminder',
      body: '$title (${_formatMoneyCents(amountCents)})',
      scheduledAt: reminderAt,
      route: '/expenses',
      entityId: id,
    );
  }

  Future<void> _openBudgetSettings() async {
    String selectedCurrency = _currency;

    final budgetController = TextEditingController(
      text: _monthlyBudgetCents > 0
          ? (_monthlyBudgetCents / 100.0).toStringAsFixed(2)
          : '',
    );

    final catControllers = <String, TextEditingController>{
      for (final c in _categories)
        c: TextEditingController(
          text: (_categoryBudgetsCents[c] ?? 0) > 0
              ? ((_categoryBudgetsCents[c] ?? 0) / 100.0)
                  .toStringAsFixed(2)
              : '',
        ),
    };

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Currency & budgets'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedCurrency,
                  decoration: const InputDecoration(
                    labelText: 'Currency',
                  ),
                  items: _currencies
                      .map(
                        (c) => DropdownMenuItem(
                          value: c,
                          child: Text(c),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    setDialogState(() {
                      selectedCurrency = v ?? 'USD';
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: budgetController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Monthly budget',
                  ),
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Category caps (optional)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                ..._categories.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextField(
                      controller: catControllers[c],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: '$c cap',
                      ),
                    ),
                  ),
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

    final monthlyCents =
        ExpenseAnalyticsService.toCents(budgetController.text.trim());

    final nextCatBudgets = <String, int>{};

    for (final c in _categories) {
      final cents = ExpenseAnalyticsService.toCents(
        catControllers[c]!.text.trim(),
      );

      if (cents > 0) {
        nextCatBudgets[c] = cents;
      }
    }

    budgetController.dispose();

    for (final ctrl in catControllers.values) {
      ctrl.dispose();
    }

    if (ok != true) return;

    try {
      await _analytics.saveBudgetConfig(
        currency: selectedCurrency,
        monthlyBudgetCents: monthlyCents < 0 ? 0 : monthlyCents,
        categoryBudgetsCents: nextCatBudgets,
      );

      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _add() async {
    final titleController = TextEditingController();
    final amountController = TextEditingController();

    String category = 'Food';
    String recurrence = 'none';

    DateTime spentOn = DateTime.now();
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
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    prefixText:
                        ExpenseAnalyticsService.currencySymbols[_currency] ??
                            '\$',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                  ),
                  items: _categories
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setDialogState(() {
                      category = value ?? 'Other';
                    });
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  decoration: const InputDecoration(
                    labelText: 'Recurrence',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'none',
                      child: Text('One-time'),
                    ),
                    DropdownMenuItem(
                      value: 'weekly',
                      child: Text('Weekly'),
                    ),
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text('Monthly'),
                    ),
                  ],
                  onChanged: (value) {
                    setDialogState(() {
                      recurrence = value ?? 'none';
                    });
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(
                    'Date: ${DateFormat('yyyy-MM-dd').format(spentOn)}',
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: spentOn,
                      firstDate: DateTime(2020, 1, 1),
                      lastDate: DateTime(2100, 12, 31),
                    );

                    if (picked != null) {
                      setDialogState(() {
                        spentOn = picked;
                      });
                    }
                  },
                ),
                const SizedBox(height: 4),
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
                            setDialogState(() {
                              reminderAt = picked;
                            });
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
                          setDialogState(() {
                            reminderAt = null;
                          });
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

    final amountCents =
        ExpenseAnalyticsService.toCents(amountText);

    titleController.dispose();
    amountController.dispose();

    if (ok != true) return;

    if (titleText.isEmpty || amountCents <= 0) {
      if (mounted) {
        showMessage(context, 'Enter a description and a valid amount.');
      }
      return;
    }

    final amountDouble = amountCents / 100.0;

    try {
      final created = await OfflineRepository.create(
        domain: 'expenses',
        endpoint: '/expenses',
        payload: <String, dynamic>{
          'title': titleText,
          'amount': amountDouble,
          'category': category,
          'recurrence': recurrence,
          'is_recurring': recurrence != 'none',
          'currency': _currency,
          'spent_on': DateFormat('yyyy-MM-dd').format(spentOn),
        },
      );

      final id = _recordId(created);

      if (reminderAt != null && id.isNotEmpty) {
        await _scheduleExpenseReminder(
          id: id,
          title: titleText,
          amountCents: amountCents,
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

  Future<void> _editExpense(Map<String, dynamic> item) async {
    final id = _recordId(item);

    if (id.isEmpty) {
      showMessage(context, 'This expense does not have a valid ID yet.');
      return;
    }

    final titleController = TextEditingController(
      text: item['title']?.toString() ?? '',
    );

    final initialCents = _parseCents(item['amount']);

    final amountController = TextEditingController(
      text: (initialCents / 100.0).toStringAsFixed(2),
    );

    String category = _categories.contains(item['category']?.toString())
        ? item['category'].toString()
        : 'Other';

    String recurrence = (item['recurrence'] ?? 'none').toString();

    DateTime spentOn = DateTime.tryParse(
          (item['spent_on'] ?? item['spent_at'] ?? '').toString(),
        ) ??
        DateTime.now();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                  ),
                ),
                TextField(
                  controller: amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    prefixText:
                        ExpenseAnalyticsService.currencySymbols[_currency] ??
                            '\$',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                  ),
                  items: _categories
                      .map(
                        (v) => DropdownMenuItem(
                          value: v,
                          child: Text(v),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    setDialogState(() {
                      category = v ?? 'Other';
                    });
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  decoration: const InputDecoration(
                    labelText: 'Recurrence',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'none',
                      child: Text('One-time'),
                    ),
                    DropdownMenuItem(
                      value: 'weekly',
                      child: Text('Weekly'),
                    ),
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text('Monthly'),
                    ),
                  ],
                  onChanged: (v) {
                    setDialogState(() {
                      recurrence = v ?? 'none';
                    });
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(
                    'Date: ${DateFormat('yyyy-MM-dd').format(spentOn)}',
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: spentOn,
                      firstDate: DateTime(2020, 1, 1),
                      lastDate: DateTime(2100, 12, 31),
                    );

                    if (picked != null) {
                      setDialogState(() {
                        spentOn = picked;
                      });
                    }
                  },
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
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );

    final titleText = titleController.text.trim();

    final amountCents = ExpenseAnalyticsService.toCents(
      amountController.text.trim(),
    );

    titleController.dispose();
    amountController.dispose();

    if (ok != true) return;

    if (titleText.isEmpty || amountCents <= 0) {
      if (mounted) {
        showMessage(context, 'Enter a description and a valid amount.');
      }
      return;
    }

    try {
      await OfflineRepository.update(
        domain: 'expenses',
        basePath: '/expenses',
        id: id,
        payload: <String, dynamic>{
          'title': titleText,
          'amount': amountCents / 100.0,
          'category': category,
          'recurrence': recurrence,
          'is_recurring': recurrence != 'none',
          'currency': _currency,
          'spent_on': DateFormat('yyyy-MM-dd').format(spentOn),
        },
      );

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

    final amountCents = _parseCents(item['amount']);
    final category = item['category']?.toString() ?? 'Other';
    final title = item['title']?.toString() ?? 'Expense';

    final picked = await _pickReminderDateTime(context);

    if (picked == null) return;

    try {
      await _scheduleExpenseReminder(
        id: id,
        title: title,
        amountCents: amountCents,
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

  List<Map<String, dynamic>> get _filteredItems {
    return _items.where((item) {
      final cat = item['category']?.toString() ?? 'Other';

      if (_filterCategory != 'All' && cat != _filterCategory) {
        return false;
      }

      if (_recurringOnly && !_isRecurringItem(item)) {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final title = (item['title'] ?? '').toString().toLowerCase();

        if (!title.contains(_searchQuery.toLowerCase())) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;

    final thisMonthCents = _summary['this_month_cents'] as int? ?? 0;
    final totalCents = _summary['total_cents'] as int? ?? 0;

    final yearlyCents = report?.yearlyTotalCents ?? totalCents;
    final filtered = _filteredItems;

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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _yearlyReport
                                    ? 'Spent this year'
                                    : 'Spent this month',
                                style: TextStyle(
                                  color: Colors.blueGrey.shade600,
                                ),
                              ),
                              Row(
                                children: [
                                  SegmentedButton<bool>(
                                    segments: const [
                                      ButtonSegment(
                                        value: false,
                                        label: Text('Mo'),
                                      ),
                                      ButtonSegment(
                                        value: true,
                                        label: Text('Yr'),
                                      ),
                                    ],
                                    selected: {_yearlyReport},
                                    onSelectionChanged: (s) {
                                      setState(() {
                                        _yearlyReport = s.first;
                                      });
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Budget & currency',
                                    onPressed: _openBudgetSettings,
                                    icon: const Icon(Icons.tune),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatMoneyCents(
                              _yearlyReport ? yearlyCents : thisMonthCents,
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .headlineLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'All recorded spending: ${_formatMoneyCents(totalCents)}',
                            style: TextStyle(
                              color: Colors.blueGrey.shade500,
                            ),
                          ),
                          if (_monthlyBudgetCents > 0) ...[
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: (thisMonthCents / _monthlyBudgetCents)
                                  .clamp(0.0, 1.0),
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Budget: ${_formatMoneyCents(thisMonthCents)} / ${_formatMoneyCents(_monthlyBudgetCents)}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (report != null &&
                                (report.isNearLimit || report.isOverBudget))
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  report.isOverBudget
                                      ? 'Monthly budget exceeded.'
                                      : 'Approaching monthly spending limit (80%+).',
                                  style: TextStyle(
                                    color: report.isOverBudget
                                        ? Colors.red.shade700
                                        : Colors.amber.shade800,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (report != null &&
                      report.last6MonthsCents.any((v) => v > 0)) ...[
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '6-Month Spending Trend',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 76,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: List.generate(6, (i) {
                                  final maxV = report.last6MonthsCents.fold<int>(
                                    1,
                                    (a, b) => a > b ? a : b,
                                  );

                                  final v = report.last6MonthsCents[i];
                                  final h = (v / maxV) * 48;

                                  return Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Container(
                                          height: h < 4 ? 4 : h,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          report.last6MonthLabels[i],
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search expenses…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                });
                              },
                            ),
                    ),
                    onChanged: (v) {
                      setState(() {
                        _searchQuery = v.trim();
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: const Text('Recurring'),
                          selected: _recurringOnly,
                          onSelected: (v) {
                            setState(() {
                              _recurringOnly = v;
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                        ...['All', ..._categories].map(
                          (cat) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(cat),
                              selected: _filterCategory == cat,
                              onSelected: (_) {
                                setState(() {
                                  _filterCategory = cat;
                                });
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const SectionTitle('Recent expenses'),
                  const SizedBox(height: 10),
                  if (filtered.isEmpty)
                    const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No expenses recorded',
                      subtitle:
                          'Add purchases as they happen to understand where your money goes.',
                    )
                  else
                    ...filtered.map((item) {
                      final cents = _parseCents(item['amount']);
                      final category =
                          item['category']?.toString() ?? 'Other';

                      final date = _formatDateShort(
                        item['spent_on'] ?? item['spent_at'],
                      );

                      final recurring = _isRecurringItem(item);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            onTap: () => _editExpense(item),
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
                                if (recurring)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 6),
                                    child: Icon(Icons.repeat, size: 16),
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
                                  _formatMoneyCents(cents),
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

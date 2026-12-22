import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<dynamic> _items = [];
  Map<String, dynamic> _summary = {};
  bool _loading = true;
  final _money = NumberFormat.simpleCurrency();

  String _formatDateShort(dynamic raw) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return '';
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        ApiService.request('/expenses'),
        ApiService.request('/expenses/summary'),
      ]);
      if (!mounted) return;
      _items = r[0] is List ? List<dynamic>.from(r[0] as List) : [];
      _summary = r[1] is Map
          ? Map<String, dynamic>.from(r[1] as Map)
          : {};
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

  Future<void> _add() async {
    final title = TextEditingController();
    final amount = TextEditingController();
    String category = 'Food';
    const cats = [
      'Food',
      'Transport',
      'Shopping',
      'Bills',
      'Health',
      'Entertainment',
      'Other',
    ];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add an expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'What was it for?'),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount',
                    prefixText: '\$',
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: cats
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setD(() => category = v ?? 'Other'),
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final titleText = title.text.trim();
    final parsed = double.tryParse(amount.text.trim());
    title.dispose();
    amount.dispose();

    if (ok != true || titleText.isEmpty || parsed == null || parsed <= 0) {
      if (ok == true && mounted) {
        showMessage(context, 'Enter a description and a valid amount.');
      }
      return;
    }

    try {
      await ApiService.request(
        '/expenses',
        method: 'POST',
        body: {
          'title': titleText,
          'amount': parsed,
          'category': category,
        },
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<dynamic, dynamic> item) async {
    try {
      await ApiService.request('/expenses/${item['id']}', method: 'DELETE');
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
                              style: TextStyle(color: Colors.blueGrey.shade600),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _money.format(
                                double.tryParse(
                                      _summary['this_month']?.toString() ?? '0',
                                    ) ??
                                    0,
                              ),
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'All recorded spending: ${_money.format(double.tryParse(_summary['total']?.toString() ?? '0') ?? 0)}',
                              style: TextStyle(color: Colors.blueGrey.shade500),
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
                      ..._items.whereType().map((raw) {
                        final item = Map<String, dynamic>.from(raw);
                        final value =
                            double.tryParse(item['amount']?.toString() ?? '0') ??
                                0;
                        final cat = item['category']?.toString() ?? 'Other';
                        final dateStr = _formatDateShort(item['spent_on']);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              leading: CircleAvatar(child: Icon(_icon(cat))),
                              title: Text(
                                item['title']?.toString() ?? '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                dateStr.isEmpty ? cat : '$cat · $dateStr',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _money.format(value),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  IconButton(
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

IconData _icon(String c) => switch (c) {
      'Food' => Icons.restaurant_outlined,
      'Transport' => Icons.directions_car_outlined,
      'Shopping' => Icons.shopping_bag_outlined,
      'Bills' => Icons.receipt_long_outlined,
      'Health' => Icons.favorite_border,
      'Entertainment' => Icons.movie_outlined,
      _ => Icons.payments_outlined,
    };
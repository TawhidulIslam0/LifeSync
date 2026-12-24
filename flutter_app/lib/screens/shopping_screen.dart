import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../widgets/common.dart';

class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});
  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  List<dynamic> _items = [];
  bool _loading = true;

  Future<void> _load() async {
    try {
      final res = await ApiService.request('/shopping', extraHeaders: {});
      if (!mounted) return;
      _items = res is List ? List<dynamic>.from(res) : [];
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

  Future<DateTime?> _pickReminderDateTime(
    BuildContext context, {
    DateTime? initial,
  }) async {
    final now = DateTime.now();
    final base = (initial != null && initial.isAfter(now))
        ? initial
        : now.add(const Duration(hours: 2));
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return null;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return null;

    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _scheduleShoppingReminder({
    required String id,
    required String itemName,
    required String quantity,
    required DateTime reminderAt,
  }) async {
    final body = quantity.isEmpty ? 'Pick up: $itemName' : 'Pick up: $itemName ($quantity)';
    await NotificationService.scheduleReminder(
      idKey: 'shopping_$id',
      categoryKey: 'lifesync_shopping',
      title: 'Shopping Reminder',
      body: body,
      scheduledAt: reminderAt,
      route: '/shopping',
      entityId: id,
    );
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final quantity = TextEditingController();
    DateTime? reminderAt;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add to shopping list'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Item'),
              ),
              TextField(
                controller: quantity,
                decoration: const InputDecoration(
                  labelText: 'Quantity (optional)',
                  hintText: 'e.g. 2 packs',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () async {
                        final picked = await _pickReminderDateTime(
                          ctx,
                          initial: reminderAt,
                        );
                        if (picked != null) {
                          setD(() => reminderAt = picked);
                        }
                      },
                      icon: const Icon(Icons.notifications_outlined),
                      label: Text(
                        reminderAt == null
                            ? 'Set reminder'
                            : DateFormat('MMM d, h:mm a').format(reminderAt!),
                      ),
                    ),
                  ),
                  if (reminderAt != null)
                    IconButton(
                      tooltip: 'Clear reminder',
                      onPressed: () => setD(() => reminderAt = null),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                ],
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    final itemName = name.text.trim();
    final itemQty = quantity.text.trim();
    name.dispose();
    quantity.dispose();

    if (ok != true || itemName.isEmpty) return;

    try {
      final created = await ApiService.request(
        '/shopping',
        method: 'POST',
        body: {'name': itemName, 'quantity': itemQty}, extraHeaders: {},
      );
      if (reminderAt != null && created is Map && created['id'] != null) {
        await _scheduleShoppingReminder(
          id: created['id'].toString(),
          itemName: itemName,
          quantity: itemQty,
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
    final id = item['id'].toString();
    final itemName = item['name']?.toString() ?? 'Item';
    final itemQty = item['quantity']?.toString().trim() ?? '';

    final picked = await _pickReminderDateTime(context);
    if (picked == null) return;

    await _scheduleShoppingReminder(
      id: id,
      itemName: itemName,
      quantity: itemQty,
      reminderAt: picked,
    );
    if (mounted) {
      showMessage(
        context,
        'Reminder set for ${DateFormat('MMM d, h:mm a').format(picked)}.',
      );
    }
  }

  Future<void> _toggle(Map<dynamic, dynamic> item, bool value) async {
    try {
      if (value) {
        await NotificationService.cancel('shopping_${item['id']}');
      }
      await ApiService.request(
        '/shopping/${item['id']}',
        method: 'PATCH',
        body: {'checked': value}, extraHeaders: {},
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<dynamic, dynamic> item) async {
    try {
      await NotificationService.cancel('shopping_${item['id']}');
      await ApiService.request('/shopping/${item['id']}', method: 'DELETE', extraHeaders: {});
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final maps = _items.whereType().toList();
    final remaining = maps.where((e) => e['checked'] != true).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add item'),
      ),
      body: _loading
          ? const LoadingView()
          : RefreshIndicator(
              onRefresh: _load,
              child: maps.isEmpty
                  ? ListView(
                      children: const [
                        EmptyState(
                          icon: Icons.shopping_basket_outlined,
                          title: 'Your list is empty',
                          subtitle:
                              'Add groceries, household supplies, or anything you need to pick up.',
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                      children: [
                        Text(
                          '$remaining items to pick up',
                          style: TextStyle(color: Colors.blueGrey.shade600),
                        ),
                        const SizedBox(height: 10),
                        ...maps.map((raw) {
                          final item = Map<String, dynamic>.from(raw);
                          final checked = item['checked'] == true;
                          final qty = item['quantity']?.toString().trim() ?? '';

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Card(
                              child: ListTile(
                                leading: Checkbox(
                                  value: checked,
                                  onChanged: (v) => _toggle(item, v ?? false),
                                ),
                                title: Text(
                                  item['name']?.toString() ?? '',
                                  style: TextStyle(
                                    decoration: checked
                                        ? TextDecoration.lineThrough
                                        : null,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: qty.isEmpty ? null : Text(qty),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!checked)
                                      IconButton(
                                        tooltip: 'Set reminder',
                                        onPressed: () => _editReminder(item),
                                        icon: const Icon(
                                          Icons.notifications_outlined,
                                          size: 20,
                                        ),
                                      ),
                                    IconButton(
                                      onPressed: () => _delete(item),
                                      icon: const Icon(Icons.close),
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
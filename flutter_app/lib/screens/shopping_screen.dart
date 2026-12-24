import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/notification_service.dart';
import '../services/offline_repository.dart';
import '../widgets/common.dart';
import '../widgets/sync_badge.dart';

class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});

  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  String _recordId(Map<String, dynamic> item) {
    final serverId = item['_server_id']?.toString();
    if (serverId != null && serverId.isNotEmpty) return serverId;

    final id = item['id']?.toString();
    if (id != null && id.isNotEmpty) return id;

    return item['_local_id']?.toString() ?? '';
  }

  String _notificationKey(Map<String, dynamic> item) {
    final stableId = item['_local_id'] ?? item['_server_id'] ?? item['id'];
    return 'shopping_$stableId';
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('shopping', '/shopping');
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

  Future<DateTime?> _pickReminderDateTime(
    BuildContext context, {
    DateTime? initial,
  }) async {
    final now = DateTime.now();
    final base = initial != null && initial.isAfter(now)
        ? initial
        : now.add(const Duration(hours: 2));

    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year, now.month, now.day),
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
    final body = quantity.isEmpty
        ? 'Pick up: $itemName'
        : 'Pick up: $itemName ($quantity)';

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
    final nameController = TextEditingController();
    final quantityController = TextEditingController();
    DateTime? reminderAt;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add to shopping list'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Item'),
                ),
                TextField(
                  controller: quantityController,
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    final itemName = nameController.text.trim();
    final itemQuantity = quantityController.text.trim();

    Future.delayed(const Duration(milliseconds: 400), () {
      nameController.dispose();
      quantityController.dispose();
    });

    if (ok != true) return;
    if (itemName.isEmpty) {
      if (mounted) showMessage(context, 'Enter an item name.');
      return;
    }

    try {
      final created = await OfflineRepository.create(
        domain: 'shopping',
        endpoint: '/shopping',
        payload: <String, dynamic>{
          'name': itemName,
          'quantity': itemQuantity,
          'checked': false,
        },
      );

      final id = _recordId(created);
      if (reminderAt != null && id.isNotEmpty) {
        await _scheduleShoppingReminder(
          id: id,
          itemName: itemName,
          quantity: itemQuantity,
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
      showMessage(context, 'This item does not have a valid ID yet.');
      return;
    }

    final itemName = item['name']?.toString() ?? 'Item';
    final itemQuantity = item['quantity']?.toString().trim() ?? '';

    final picked = await _pickReminderDateTime(context);
    if (picked == null) return;

    try {
      await _scheduleShoppingReminder(
        id: id,
        itemName: itemName,
        quantity: itemQuantity,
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

  Future<void> _toggle(Map<String, dynamic> item, bool checked) async {
    final id = _recordId(item);
    if (id.isEmpty) return;

    try {
      await OfflineRepository.patch(
        domain: 'shopping',
        basePath: '/shopping',
        id: id,
        changes: <String, dynamic>{'checked': checked},
      );

      if (checked) {
        await NotificationService.cancel(_notificationKey(item));
      }

      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = _recordId(item);
    if (id.isEmpty) return;

    try {
      await OfflineRepository.delete(
        domain: 'shopping',
        basePath: '/shopping',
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
    final remaining = _items.where((item) => item['checked'] != true).length;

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
              child: _items.isEmpty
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
                        ..._items.map((item) {
                          final checked = item['checked'] == true;
                          final quantity =
                              item['quantity']?.toString().trim() ?? '';

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Card(
                              child: ListTile(
                                leading: Checkbox(
                                  value: checked,
                                  onChanged: (value) {
                                    _toggle(item, value ?? false);
                                  },
                                ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item['name']?.toString() ?? '',
                                        style: TextStyle(
                                          decoration: checked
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
                                subtitle:
                                    quantity.isEmpty ? null : Text(quantity),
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
                                      tooltip: 'Delete item',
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

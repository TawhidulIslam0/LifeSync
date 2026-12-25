import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/notification_service.dart';
import '../services/offline_repository.dart';
import '../services/shopping_list_service.dart';
import '../widgets/common.dart';
import '../widgets/sync_badge.dart';

class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});

  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  final ShoppingListService _service = ShoppingListService();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _items = [];
  List<ShoppingListMeta> _lists = const [
    ShoppingListMeta(
      id: ShoppingListService.defaultListId,
      name: 'Groceries',
      isReusable: true,
    ),
  ];
  String _activeListId = ShoppingListService.defaultListId;
  String _statusFilter = 'all'; // 'all' | 'pending' | 'completed'
  String _searchQuery = '';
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

  ShoppingListMeta get _activeList {
    for (final list in _lists) {
      if (list.id == _activeListId) return list;
    }
    return _lists.first;
  }

  bool _belongsToActiveList(Map<String, dynamic> item) {
    final listId = item['list_id']?.toString();
    if (listId == null || listId.isEmpty) {
      return _activeListId == ShoppingListService.defaultListId;
    }
    return listId == _activeListId;
  }

  String _formatMoneyCents(int cents) {
    return '\$${(cents / 100.0).toStringAsFixed(2)}';
  }

  Future<void> _load() async {
    try {
      final rows = await OfflineRepository.list('shopping', '/shopping');
      final lists = await _service.loadLists();
      if (!mounted) return;

      final activeStillExists = lists.any((l) => l.id == _activeListId);
      setState(() {
        _items = rows;
        _lists = lists;
        if (!activeStillExists && lists.isNotEmpty) {
          _activeListId = lists.first.id;
        }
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

  Future<void> _createListDialog() async {
    final nameController = TextEditingController();
    bool reusable = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('New shopping list'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'List name',
                  hintText: 'e.g. Weekly Groceries',
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reusable list'),
                subtitle: const Text('Uncheck items to reuse later'),
                value: reusable,
                onChanged: (v) => setDialogState(() => reusable = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    final name = nameController.text.trim();
    Future.delayed(const Duration(milliseconds: 400), nameController.dispose);

    if (ok != true || name.isEmpty) return;

    final id = 'list_${DateTime.now().millisecondsSinceEpoch}';
    final meta = ShoppingListMeta(id: id, name: name, isReusable: reusable);
    await _service.saveList(meta);
    if (!mounted) return;
    setState(() => _activeListId = id);
    await _load();
  }

  Future<void> _resetReusableList(List<Map<String, dynamic>> listItems) async {
    try {
      for (final item in listItems) {
        if (item['checked'] == true) {
          final id = _recordId(item);
          if (id.isEmpty) continue;
          await OfflineRepository.patch(
            domain: 'shopping',
            basePath: '/shopping',
            id: id,
            changes: <String, dynamic>{'checked': false},
          );
        }
      }
      if (!mounted) return;
      await _load();
      if (mounted) showMessage(context, 'Reusable list reset for next trip.');
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _shareActiveList(List<Map<String, dynamic>> listItems) async {
    final text = _service.formatShareText(_activeList, listItems);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      showMessage(context, 'Shopping list copied to clipboard.');
    }
  }

  Future<void> _add() async {
    final nameController = TextEditingController();
    final quantityController = TextEditingController(text: '1');
    final priceController = TextEditingController();
    String category = ShoppingListService.categories.first;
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
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantity',
                    hintText: 'e.g. 2',
                  ),
                ),
                TextField(
                  controller: priceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Estimated price (optional)',
                    prefixText: '\$',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: ShoppingListService.categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setDialogState(() => category = v ?? 'Other'),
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
    final qty = ShoppingListService.parseQuantity(quantityController.text.trim());
    final priceCents =
        ShoppingListService.priceToCents(priceController.text.trim());

    Future.delayed(const Duration(milliseconds: 400), () {
      nameController.dispose();
      quantityController.dispose();
      priceController.dispose();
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
          'list_id': _activeListId,
          'name': itemName,
          'category': category,
          'quantity': qty,
          'estimated_price_cents': priceCents < 0 ? 0 : priceCents,
          'checked': false,
        },
      );

      final id = _recordId(created);
      if (reminderAt != null && id.isNotEmpty) {
        await _scheduleShoppingReminder(
          id: id,
          itemName: itemName,
          quantity: '$qty',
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
    final listItems = _items.where(_belongsToActiveList).toList();
    final summary = ShoppingListService.summarizeItems(listItems);

    final visibleItems = listItems.where((item) {
      final checked = item['checked'] == true;
      if (_statusFilter == 'pending' && checked) return false;
      if (_statusFilter == 'completed' && !checked) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final name = (item['name'] ?? '').toString().toLowerCase();
        final cat = (item['category'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !cat.contains(q)) return false;
      }
      return true;
    }).toList();

    final remaining = listItems.where((item) => item['checked'] != true).length;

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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ..._lists.map(
                          (list) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                list.isReusable
                                    ? '${list.name} (Reusable)'
                                    : list.name,
                              ),
                              selected: list.id == _activeListId,
                              onSelected: (_) =>
                                  setState(() => _activeListId = list.id),
                            ),
                          ),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 18),
                          label: const Text('New list'),
                          onPressed: _createListDialog,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$remaining items to pick up',
                                  style: TextStyle(color: Colors.blueGrey.shade600),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Est. total: ${_formatMoneyCents(summary.totalCents)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  'Pending: ${_formatMoneyCents(summary.pendingCents)} · Done: ${_formatMoneyCents(summary.completedCents)}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (_activeList.isReusable)
                            IconButton(
                              tooltip: 'Reset reusable list',
                              onPressed: () => _resetReusableList(listItems),
                              icon: const Icon(Icons.restart_alt),
                            ),
                          IconButton(
                            tooltip: 'Copy / share list',
                            onPressed: () => _shareActiveList(listItems),
                            icon: const Icon(Icons.share_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search items or categories…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _statusFilter == 'all',
                        onSelected: (_) => setState(() => _statusFilter = 'all'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Pending'),
                        selected: _statusFilter == 'pending',
                        onSelected: (_) =>
                            setState(() => _statusFilter = 'pending'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Completed'),
                        selected: _statusFilter == 'completed',
                        onSelected: (_) =>
                            setState(() => _statusFilter = 'completed'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (visibleItems.isEmpty)
                    const EmptyState(
                      icon: Icons.shopping_basket_outlined,
                      title: 'Your list is empty',
                      subtitle:
                          'Add groceries, household supplies, or anything you need to pick up.',
                    )
                  else
                    ...visibleItems.map((item) {
                      final checked = item['checked'] == true;
                      final qty = ShoppingListService.parseQuantity(
                        item['quantity'] ?? 1,
                      );
                      final category = (item['category'] ?? 'Other').toString();
                      final lineCents = ShoppingListService.lineTotalCents(item);
                      final subtitle = lineCents > 0
                          ? '$qty × · $category · ${_formatMoneyCents(lineCents)}'
                          : '$qty × · $category';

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
                            subtitle: Text(subtitle),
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
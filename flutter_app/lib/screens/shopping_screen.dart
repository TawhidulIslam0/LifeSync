import 'package:flutter/material.dart';
import '../services/api_service.dart';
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
      final res = await ApiService.request('/shopping');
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

  Future<void> _add() async {
    final name = TextEditingController();
    final quantity = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
    );

    final itemName = name.text.trim();
    final itemQty = quantity.text.trim();
    name.dispose();
    quantity.dispose();

    if (ok != true || itemName.isEmpty) return;

    try {
      await ApiService.request(
        '/shopping',
        method: 'POST',
        body: {'name': itemName, 'quantity': itemQty},
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _toggle(Map<dynamic, dynamic> item, bool value) async {
    try {
      await ApiService.request(
        '/shopping/${item['id']}',
        method: 'PATCH',
        body: {'checked': value},
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<dynamic, dynamic> item) async {
    try {
      await ApiService.request('/shopping/${item['id']}', method: 'DELETE');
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
                                trailing: IconButton(
                                  onPressed: () => _delete(item),
                                  icon: const Icon(Icons.close),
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
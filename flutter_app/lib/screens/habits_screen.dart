import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

class HabitsScreen extends StatefulWidget {
  const HabitsScreen({super.key});
  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> {
  List<dynamic> _items = [];
  bool _loading = true;

  Future<void> _load() async {
    try {
      final res = await ApiService.request('/habits');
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
    int target = 7;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Create a habit'),
          content: Column(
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
                decoration: const InputDecoration(labelText: 'Target per week'),
                items: List.generate(
                  7,
                  (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1} days')),
                ),
                onChanged: (v) => setD(() => target = v ?? 7),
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
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    final habitName = name.text.trim();
    name.dispose();

    if (ok != true || habitName.isEmpty) return;

    try {
      await ApiService.request(
        '/habits',
        method: 'POST',
        body: {'name': habitName, 'target_per_week': target},
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _check(Map<dynamic, dynamic> item) async {
    try {
      await ApiService.request('/habits/${item['id']}/check-in', method: 'POST');
      if (!mounted) return;
      await _load();
      if (mounted) showMessage(context, 'Habit checked in. Nice work!');
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
    }
  }

  Future<void> _delete(Map<dynamic, dynamic> item) async {
    try {
      await ApiService.request('/habits/${item['id']}', method: 'DELETE');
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
                          ..._items.whereType().map((raw) {
                            final item = Map<String, dynamic>.from(raw);
                            final done = item['done_today'] == true;
                            final count = int.tryParse(
                                  item['completed_this_week']?.toString() ?? '0',
                                ) ??
                                0;
                            final target = int.tryParse(
                                  item['target_per_week']?.toString() ?? '7',
                                ) ??
                                7;
                            final safeTarget = target <= 0 ? 1 : target;
                            final progress = (count / safeTarget).clamp(0.0, 1.0);

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item['name']?.toString() ?? '',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            onPressed: () => _delete(item),
                                            icon: const Icon(Icons.delete_outline),
                                          ),
                                        ],
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: LinearProgressIndicator(
                                              value: progress,
                                              minHeight: 7,
                                              borderRadius: BorderRadius.circular(8),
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
                                          onPressed: done ? null : () => _check(item),
                                          icon: Icon(
                                            done ? Icons.check : Icons.done_all,
                                          ),
                                          label: Text(done ? 'Done today' : 'Check in'),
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
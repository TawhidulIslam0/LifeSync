import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  List<dynamic> _tasks = [];
  List<dynamic> _habits = [];
  Map<String, dynamic> _money = {};

  String _formatDateShort(dynamic raw) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return 'No due date';
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<dynamic>([
        ApiService.request('/tasks', extraHeaders: {}),
        ApiService.request('/habits', extraHeaders: {}),
        ApiService.request('/expenses/summary', extraHeaders: {}),
      ]);
      if (!mounted) return;
      _tasks = results[0] is List ? List<dynamic>.from(results[0] as List) : [];
      _habits = results[1] is List ? List<dynamic>.from(results[1] as List) : [];
      _money = results[2] is Map
          ? Map<String, dynamic>.from(results[2] as Map)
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

  @override
  Widget build(BuildContext context) {
    final name =
        ApiService.currentUser?['name']?.toString().split(' ').first ?? 'there';
    final pending = _tasks.where((e) => e is Map && e['completed'] != true).length;
    final currency = ApiService.currentUser?['currency']?.toString() ?? 'USD';
    final amount = double.tryParse(_money['this_month']?.toString() ?? '0') ?? 0;
    final progress = _tasks.isEmpty ? 0.0 : (_tasks.length - pending) / _tasks.length;
    final upcomingTasks = _tasks
        .whereType()
        .where((e) => e['completed'] != true)
        .take(4)
        .toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Hello, $name 👋',
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                Text(
                  DateFormat('EEEE, MMMM d').format(DateTime.now()),
                  style: TextStyle(color: Colors.blueGrey.shade600),
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(context).colorScheme.tertiary,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'A little progress adds up.',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$pending things left on your list',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 15),
                      LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        backgroundColor: Colors.white24,
                        color: Colors.white,
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.65,
                  children: [
                    _StatCard(
                      icon: Icons.check_circle_outline,
                      label: 'Tasks left',
                      value: '$pending',
                    ),
                    _StatCard(
                      icon: Icons.flag_outlined,
                      label: 'Your habits',
                      value: '${_habits.length}',
                    ),
                    _StatCard(
                      icon: Icons.payments_outlined,
                      label: 'Spent this month',
                      value: NumberFormat.simpleCurrency(name: currency)
                          .format(amount),
                    ),
                    const _StatCard(
                      icon: Icons.shopping_bag_outlined,
                      label: 'Keep it moving',
                      value: 'One step at a time',
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const SectionTitle('Upcoming tasks'),
                const SizedBox(height: 10),
                if (upcomingTasks.isEmpty)
                  const EmptyState(
                    icon: Icons.event_available_outlined,
                    title: 'Nothing on your list yet',
                    subtitle: 'Add a task when something needs your attention.',
                  )
                else
                  ...upcomingTasks.map(
                    (t) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.radio_button_unchecked),
                        title: Text(t['title']?.toString() ?? ''),
                        subtitle: Text(_formatDateShort(t['due_date'])),
                        dense: true,
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh overview'),
                ),
              ],
            ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label, value;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              Text(
                label,
                style: TextStyle(color: Colors.blueGrey.shade500, fontSize: 12),
              ),
            ],
          ),
        ),
      );
}
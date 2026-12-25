import 'package:flutter/material.dart';
import '../services/dashboard_service.dart';
import '../widgets/lifesync_ui.dart';

class DashboardScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigateTab;

  const DashboardScreen({
    super.key,
    this.onNavigateTab,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final DashboardService _service = DashboardService();
  late Future<DashboardSnapshot> _snapshotFuture;

  @override
  void initState() {
    super.initState();
    _snapshotFuture = _service.loadSnapshot();
  }

  Future<void> _refresh() async {
    final next = _service.loadSnapshot();
    // Block body: setState must not receive a Future.
    setState(() {
      _snapshotFuture = next;
    });
    await next;
  }

  void _goToTab(int index) {
    widget.onNavigateTab?.call(index);
  }

  String _formatDate(Object? raw, {bool withTime = false}) {
    final date = parseDate(raw);
    if (date == null) return '';
    final l10n = MaterialLocalizations.of(context);
    final day = l10n.formatMediumDate(date);
    if (!withTime) return day;
    final time = l10n.formatTimeOfDay(TimeOfDay.fromDateTime(date));
    return '$day, $time';
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<DashboardSnapshot>(
        future: _snapshotFuture,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorStateView(
              message: 'Could not load dashboard: ${snap.error}',
              onRetry: _refresh,
            );
          }

          final data = snap.data!;
          final pct = (data.dailyCompletionPct * 100).round();
          final topCategory = _topExpenseCategory(data.monthlyExpenseByCategory);

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pageH,
              vertical: AppSpacing.sectionGap,
            ),
            children: [
              _HeroProgressCard(
                pct: pct,
                progress: data.dailyCompletionPct,
                todayCount: data.todayTasks.length,
                habitsDone: data.habitsCompletedToday,
                habitsTotal: data.habitsTotal,
                overdueCount: data.overdueTasks.length,
              ),
              const SizedBox(height: 12),
              _QuickAddRow(
                onTask: () => _goToTab(1),
                onHabit: () => _goToTab(2),
                onExpense: () => _goToTab(4),
                onCalendar: () => _goToTab(3),
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              _SummaryPair(
                habitsDone: data.habitsCompletedToday,
                habitsTotal: data.habitsTotal,
                monthlyTotal: data.monthlyExpenseTotal,
                topCategory: topCategory,
                onHabitsTap: () => _goToTab(2),
                onMoneyTap: () => _goToTab(4),
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              _TasksCard(
                title: 'Focus Today',
                actionLabel: 'See all',
                onAction: () => _goToTab(1),
                overdueTasks: data.overdueTasks,
                todayTasks: data.todayTasks,
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              _WeeklyChartCard(counts: data.weeklyCompletedByDay),
              const SizedBox(height: AppSpacing.sectionGap),
              _ListCard(
                title: 'Upcoming Deadlines',
                emptyText: 'No deadlines in the next 14 days.',
                items: data.upcomingDeadlines.map((t) {
                  return _RowItem(
                    icon: Icons.flag_outlined,
                    title: (t['title'] ?? 'Task').toString(),
                    subtitle: _formatDate(taskDue(t)),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              _ListCard(
                title: 'Upcoming Reminders',
                emptyText: 'No reminders scheduled.',
                items: data.upcomingReminders.map((r) {
                  return _RowItem(
                    icon: Icons.notifications_active_outlined,
                    title: (r['title'] ?? 'Reminder').toString(),
                    subtitle: _formatDate(reminderTime(r), withTime: true),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              _ListCard(
                title: 'Recent Activity',
                emptyText: 'No recent activity yet.',
                items: data.recentActivity.map((a) {
                  return _RowItem(
                    icon: _iconForDomain(a.domain),
                    title: a.title,
                    subtitle: a.subtitle,
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }

  String? _topExpenseCategory(Map<String, double> byCategory) {
    if (byCategory.isEmpty) return null;
    return byCategory.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
  }

  IconData _iconForDomain(String domain) {
    switch (domain) {
      case 'habits':
        return Icons.check_circle_outline;
      case 'expenses':
        return Icons.receipt_long_outlined;
      case 'shopping':
        return Icons.shopping_bag_outlined;
      default:
        return Icons.task_alt;
    }
  }
}

class _HeroProgressCard extends StatelessWidget {
  final int pct;
  final double progress;
  final int todayCount;
  final int habitsDone;
  final int habitsTotal;
  final int overdueCount;

  const _HeroProgressCard({
    required this.pct,
    required this.progress,
    required this.todayCount,
    required this.habitsDone,
    required this.habitsTotal,
    required this.overdueCount,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Daily Completion',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '$pct%',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text('Today: $todayCount tasks'),
                Text('Habits: $habitsDone/$habitsTotal'),
                Text(
                  'Overdue: $overdueCount',
                  style: TextStyle(
                    color: overdueCount > 0 ? scheme.error : null,
                    fontWeight: overdueCount > 0 ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAddRow extends StatelessWidget {
  final VoidCallback onTask;
  final VoidCallback onHabit;
  final VoidCallback onExpense;
  final VoidCallback onCalendar;

  const _QuickAddRow({
    required this.onTask,
    required this.onHabit,
    required this.onExpense,
    required this.onCalendar,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ActionChip(
            avatar: const Icon(Icons.add_task, size: 18),
            label: const Text('Task'),
            onPressed: onTask,
          ),
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.flag, size: 18),
            label: const Text('Habit'),
            onPressed: onHabit,
          ),
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.attach_money, size: 18),
            label: const Text('Expense'),
            onPressed: onExpense,
          ),
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.calendar_month, size: 18),
            label: const Text('Calendar'),
            onPressed: onCalendar,
          ),
        ],
      ),
    );
  }
}

class _SummaryPair extends StatelessWidget {
  final int habitsDone;
  final int habitsTotal;
  final double monthlyTotal;
  final String? topCategory;
  final VoidCallback onHabitsTap;
  final VoidCallback onMoneyTap;

  const _SummaryPair({
    required this.habitsDone,
    required this.habitsTotal,
    required this.monthlyTotal,
    required this.topCategory,
    required this.onHabitsTap,
    required this.onMoneyTap,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = habitsTotal == 0 ? 0.0 : habitsDone / habitsTotal;
    return Row(
      children: [
        Expanded(
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onHabitsTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Habits Today',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$habitsDone / $habitsTotal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: ratio.clamp(0.0, 1.0)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onMoneyTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Monthly Spend',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '\$${monthlyTotal.toStringAsFixed(0)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      topCategory == null ? 'No expenses yet' : 'Top: $topCategory',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TasksCard extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback onAction;
  final List<Record> overdueTasks;
  final List<Record> todayTasks;

  const _TasksCard({
    required this.title,
    required this.actionLabel,
    required this.onAction,
    required this.overdueTasks,
    required this.todayTasks,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final overduePreview = overdueTasks.take(3).toList();
    final todayPreview = todayTasks.take(4).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: title,
              actionLabel: actionLabel,
              onAction: onAction,
            ),
            if (overduePreview.isNotEmpty) ...[
              Text(
                'Overdue',
                style: TextStyle(
                  color: scheme.error,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              ...overduePreview.map(
                (t) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.warning_amber_rounded, color: scheme.error),
                  title: Text(
                    (t['title'] ?? 'Task').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const Divider(),
            ],
            if (todayPreview.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No tasks due today.'),
              )
            else
              ...todayPreview.map((t) {
                final done = parseBool(t['completed'] ?? t['is_completed']);
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    done ? Icons.check_circle : Icons.radio_button_unchecked,
                  ),
                  title: Text(
                    (t['title'] ?? 'Task').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      decoration: done ? TextDecoration.lineThrough : null,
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

class _WeeklyChartCard extends StatelessWidget {
  final List<int> counts;

  const _WeeklyChartCard({required this.counts});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxVal = counts.fold<int>(1, (a, b) => a > b ? a : b);
    const labels = ['6d', '5d', '4d', '3d', '2d', '1d', 'Today'];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(title: 'Weekly Productivity'),
            const SizedBox(height: 12),
            SizedBox(
              height: 110,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(7, (i) {
                  final v = i < counts.length ? counts[i] : 0;
                  final h = (v / maxVal) * 56;
                  return Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '$v',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const SizedBox(height: 4),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                          height: h < 6 ? 6 : h,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: i == 6
                                ? scheme.primary
                                : scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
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
    );
  }
}

class _RowItem {
  final IconData icon;
  final String title;
  final String subtitle;

  const _RowItem({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

class _ListCard extends StatelessWidget {
  final String title;
  final String emptyText;
  final List<_RowItem> items;

  const _ListCard({
    required this.title,
    required this.emptyText,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: title),
            const SizedBox(height: 6),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(emptyText),
              )
            else
              ...items.map(
                (item) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(item.icon, size: 20),
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: item.subtitle.isEmpty
                      ? null
                      : Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
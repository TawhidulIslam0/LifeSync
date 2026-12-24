import 'package:flutter/material.dart';
import '../models/calendar_entry.dart';
import '../services/calendar_service.dart';

enum CalendarViewMode { month, week, day }

class CalendarScreen extends StatefulWidget {
  final CalendarService calendarService;
  final void Function(CalendarEntry entry)? onEditEntry;
  final Future<void> Function(CalendarEntry entry)? onExportEntry;

  const CalendarScreen({
    super.key,
    required this.calendarService,
    this.onEditEntry,
    this.onExportEntry,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  CalendarViewMode _mode = CalendarViewMode.month;
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  bool _loading = true;
  List<CalendarEntry> _entries = [];

  final Set<String> _selectedCategories = {
    'task',
    'recurring',
    'habit',
    'reminder',
    'deadline',
    'event',
  };

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    setState(() => _loading = true);
    final firstOfMonth = DateTime(_focusedDay.year, _focusedDay.month, 1);
    final lastOfMonth = DateTime(_focusedDay.year, _focusedDay.month + 1, 0);
    final rangeStart = firstOfMonth.subtract(const Duration(days: 7));
    final rangeEnd = lastOfMonth.add(const Duration(days: 14));

    final items = await widget.calendarService.getEntriesForRange(
      start: rangeStart,
      end: rangeEnd,
      categories: _selectedCategories,
    );

    if (!mounted) return;
    setState(() {
      _entries = items;
      _loading = false;
    });
  }

  void _shiftDate(int delta) {
    setState(() {
      if (_mode == CalendarViewMode.month) {
        _focusedDay = DateTime(_focusedDay.year, _focusedDay.month + delta, 1);
        _selectedDay = _focusedDay;
      } else if (_mode == CalendarViewMode.week) {
        _focusedDay = _focusedDay.add(Duration(days: delta * 7));
        _selectedDay = _focusedDay;
      } else {
        _focusedDay = _focusedDay.add(Duration(days: delta));
        _selectedDay = _focusedDay;
      }
    });
    _loadEntries();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<CalendarEntry> _entriesForDay(DateTime day) =>
      _entries.where((e) => _isSameDay(e.startAt, day)).toList();

  @override
  Widget build(BuildContext context) {
    final dayEntries = _entriesForDay(_selectedDay);
    final now = DateTime.now();
    final upcoming = _entries
        .where((e) => !e.startAt.isBefore(DateTime(now.year, now.month, now.day)))
        .take(5)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          TextButton(
            onPressed: () {
              final today = DateTime.now();
              setState(() {
                _focusedDay = today;
                _selectedDay = today;
              });
              _loadEntries();
            },
            child: const Text('Today'),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildToolbar(),
          _buildFilterChips(),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (_mode == CalendarViewMode.month) _buildMonthGrid(),
                      if (_mode == CalendarViewMode.week) _buildWeekStrip(),
                      const SizedBox(height: 12),
                      Text(
                        _mode == CalendarViewMode.day
                            ? 'Agenda — ${_formatDate(_selectedDay)}'
                            : 'Entries for ${_formatDate(_selectedDay)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (dayEntries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text('No items for this date.'),
                        )
                      else
                        ...dayEntries.map(_buildEntryTile),
                      const SizedBox(height: 16),
                      Text(
                        'Upcoming',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      ...upcoming.map(_buildEntryTile),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _shiftDate(-1),
          ),
          Expanded(
            child: Center(
              child: Text(
                '${_monthName(_focusedDay.month)} ${_focusedDay.year}',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _shiftDate(1),
          ),
          SegmentedButton<CalendarViewMode>(
            segments: const [
              ButtonSegment(value: CalendarViewMode.month, label: Text('M')),
              ButtonSegment(value: CalendarViewMode.week, label: Text('W')),
              ButtonSegment(value: CalendarViewMode.day, label: Text('D')),
            ],
            selected: {_mode},
            onSelectionChanged: (set) => setState(() => _mode = set.first),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    const labels = {
      'task': 'Tasks',
      'recurring': 'Recurring',
      'habit': 'Habits',
      'reminder': 'Reminders',
      'deadline': 'Deadlines',
      'event': 'Events',
    };

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: labels.entries.map((entry) {
          final active = _selectedCategories.contains(entry.key);
          final color = Color(CalendarService.categoryColors[entry.key] ?? 0xFF2563EB);
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              selected: active,
              label: Text(entry.value),
              avatar: CircleAvatar(backgroundColor: color, radius: 6),
              onSelected: (selected) {
                setState(() {
                  if (selected) {
                    _selectedCategories.add(entry.key);
                  } else if (_selectedCategories.length > 1) {
                    _selectedCategories.remove(entry.key);
                  }
                });
                _loadEntries();
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildMonthGrid() {
    final firstDay = DateTime(_focusedDay.year, _focusedDay.month, 1);
    final startOffset = firstDay.weekday % 7;
    final daysInMonth = DateTime(_focusedDay.year, _focusedDay.month + 1, 0).day;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7),
      itemCount: startOffset + daysInMonth,
      itemBuilder: (context, index) {
        if (index < startOffset) return const SizedBox.shrink();
        final day = DateTime(_focusedDay.year, _focusedDay.month, index - startOffset + 1);
        final isSelected = _isSameDay(day, _selectedDay);
        final items = _entriesForDay(day);

        return InkWell(
          onTap: () => setState(() => _selectedDay = day),
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? Theme.of(context).colorScheme.primary : Colors.white12,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${day.day}'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 2,
                  children: items.take(3).map((e) {
                    return CircleAvatar(
                      radius: 3,
                      backgroundColor: Color(e.colorValue),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWeekStrip() {
    final startOfWeek = _selectedDay.subtract(Duration(days: _selectedDay.weekday % 7));
    return SizedBox(
      height: 76,
      child: Row(
        children: List.generate(7, (i) {
          final day = startOfWeek.add(Duration(days: i));
          final selected = _isSameDay(day, _selectedDay);
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedDay = day),
              child: Card(
                color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_weekdayShort(day.weekday)),
                    Text('${day.day}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildEntryTile(CalendarEntry entry) {
    final color = Color(entry.colorValue);
    return Card(
      child: ListTile(
        leading: Icon(widget.calendarService.iconForCategory(entry.category), color: color),
        title: Text(entry.title),
        subtitle: Text(
          [
            _formatDate(entry.startAt),
            if (entry.subtitle != null && entry.subtitle!.isNotEmpty) entry.subtitle!,
          ].join(' • '),
        ),
        trailing: widget.onExportEntry == null
            ? null
            : IconButton(
                icon: const Icon(Icons.calendar_month_outlined),
                tooltip: 'Export to device calendar',
                onPressed: () => widget.onExportEntry!(entry),
              ),
        onTap: () => widget.onEditEntry?.call(entry),
      ),
    );
  }

  String _formatDate(DateTime d) => '${_monthName(d.month)} ${d.day}, ${d.year}';

  String _monthName(int m) => const [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ][m - 1];

  String _weekdayShort(int w) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][w - 1];
}
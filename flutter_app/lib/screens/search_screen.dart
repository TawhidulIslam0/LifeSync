import 'package:flutter/material.dart';

import '../services/local_db.dart';
import '../services/sync_service.dart';

class SearchScreen extends StatefulWidget {
  final ValueChanged<String> onSelect;

  const SearchScreen({super.key, required this.onSelect});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchResult {
  final String domain;
  final String title;
  final String subtitle;
  final IconData icon;

  const _SearchResult({
    required this.domain,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final Map<String, List<Map<String, dynamic>>> _records = {};
  bool _loading = true;
  String? _error;

  static const _domains = ['tasks', 'habits', 'expenses', 'notes'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await SyncService.syncNow(pullRemote: true);
      for (final domain in _domains) {
        _records[domain] = await LocalDb.getRecords(domain);
      }
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  List<_SearchResult> _searchResults() {
    final query = _controller.text.trim().toLowerCase();
    if (query.isEmpty) return [];

    final results = <_SearchResult>[];
    for (final row in _records['tasks'] ?? const []) {
      final title = (row['title'] ?? '').toString();
      final notes = (row['notes'] ?? '').toString();
      if (_matches(query, [title, notes])) {
        results.add(
          _SearchResult(
            domain: 'tasks',
            title: title.isEmpty ? 'Task' : title,
            subtitle: notes.isEmpty ? 'Task' : 'Task · $notes',
            icon: Icons.checklist_outlined,
          ),
        );
      }
    }
    for (final row in _records['habits'] ?? const []) {
      final title = (row['name'] ?? row['title'] ?? '').toString();
      if (_matches(query, [title, row['category']?.toString() ?? ''])) {
        results.add(
          _SearchResult(
            domain: 'habits',
            title: title.isEmpty ? 'Habit' : title,
            subtitle: 'Habit',
            icon: Icons.flag_outlined,
          ),
        );
      }
    }
    for (final row in _records['expenses'] ?? const []) {
      final title = (row['title'] ?? row['description'] ?? '').toString();
      final category = (row['category'] ?? 'Other').toString();
      if (_matches(query, [title, category])) {
        results.add(
          _SearchResult(
            domain: 'expenses',
            title: title.isEmpty ? 'Expense' : title,
            subtitle: 'Expense · $category',
            icon: Icons.account_balance_wallet_outlined,
          ),
        );
      }
    }
    for (final row in _records['notes'] ?? const []) {
      final title = (row['title'] ?? '').toString();
      final body = (row['body'] ?? '').toString();
      if (_matches(query, [title, body])) {
        results.add(
          _SearchResult(
            domain: 'notes',
            title: title.isEmpty ? 'Note' : title,
            subtitle: 'Note',
            icon: Icons.sticky_note_2_outlined,
          ),
        );
      }
    }
    return results;
  }

  bool _matches(String query, List<String> fields) =>
      fields.any((field) => field.toLowerCase().contains(query));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = _searchResults();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search tasks, habits, expenses, notes',
            border: InputBorder.none,
          ),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              onPressed: () {
                _controller.clear();
                setState(() {});
              },
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Search could not load: $_error'))
          : results.isEmpty
          ? Center(
              child: Text(
                _controller.text.trim().isEmpty
                    ? 'Search across your LifeSync records.'
                    : 'No matching items.',
              ),
            )
          : ListView.separated(
              itemCount: results.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final result = results[index];
                return ListTile(
                  leading: Icon(result.icon),
                  title: Text(
                    result.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    result.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => widget.onSelect(result.domain),
                );
              },
            ),
    );
  }
}

import 'local_db.dart';

class ShoppingListMeta {
  final String id;
  final String name;
  final bool isReusable;

  const ShoppingListMeta({
    required this.id,
    required this.name,
    required this.isReusable,
  });

  factory ShoppingListMeta.fromMap(Map<String, dynamic> raw) {
    return ShoppingListMeta(
      id: (raw['id'] ?? 'default').toString(),
      name: (raw['name'] ?? 'Groceries').toString(),
      isReusable: raw['is_reusable'] == true,
    );
  }
}

class ShoppingCostSummary {
  final int pendingCents;
  final int completedCents;
  final int totalCents;

  const ShoppingCostSummary({
    required this.pendingCents,
    required this.completedCents,
    required this.totalCents,
  });
}

class ShoppingListService {
  static const String defaultListId = 'default';

  static const List<String> categories = [
    'Produce',
    'Dairy & Eggs',
    'Meat & Seafood',
    'Pantry',
    'Bakery',
    'Beverages',
    'Household',
    'Personal Care',
    'Other',
  ];

  static int priceToCents(Object? raw) {
    if (raw is int) return raw * 100;
    if (raw is num) return (raw.toDouble() * 100).round();
    final parsed = double.tryParse(raw?.toString() ?? '') ?? 0.0;
    return (parsed * 100).round();
  }

  static int parseQuantity(Object? raw) {
    if (raw is int) return raw <= 0 ? 1 : raw;
    if (raw is num) {
      final v = raw.round();
      return v <= 0 ? 1 : v;
    }
    final parsed = int.tryParse(raw?.toString() ?? '') ?? 1;
    return parsed <= 0 ? 1 : parsed;
  }

  static int lineTotalCents(Map<String, dynamic> item) {
    final qty = parseQuantity(item['quantity'] ?? item['qty'] ?? 1);
    final unitCents = priceToCents(
      item['estimated_price_cents'] ?? item['estimated_price'] ?? item['price'] ?? 0,
    );
    return qty * unitCents;
  }

  static ShoppingCostSummary summarizeItems(
    List<Map<String, dynamic>> items,
  ) {
    int pending = 0;
    int completed = 0;
    for (final item in items) {
      if (item['deleted_at'] != null || item['deleted'] == true) continue;
      final done = _toBool(item['checked'] ?? item['completed'] ?? item['is_checked']);
      final cents = lineTotalCents(item);
      if (done) {
        completed += cents;
      } else {
        pending += cents;
      }
    }
    return ShoppingCostSummary(
      pendingCents: pending,
      completedCents: completed,
      totalCents: pending + completed,
    );
  }

  Future<List<ShoppingListMeta>> loadLists() async {
    try {
      final rows = await LocalDb.getRecords('shopping_lists');
      final lists = rows
          .where((r) => r['deleted_at'] == null && r['deleted'] != true)
          .map(ShoppingListMeta.fromMap)
          .toList();
      if (lists.isNotEmpty) return lists;
    } catch (_) {}
    return const [
      ShoppingListMeta(
        id: defaultListId,
        name: 'Groceries',
        isReusable: true,
      ),
    ];
  }

  Future<void> saveList(ShoppingListMeta meta) async {
    await LocalDb.upsertRecord(
      domain: 'shopping_lists',
      localId: meta.id,
      data: <String, dynamic>{
        'id': meta.id,
        'name': meta.name,
        'is_reusable': meta.isReusable,
      },
      syncStatus: 'synced',
    );
  }

  String formatShareText(
    ShoppingListMeta listMeta,
    List<Map<String, dynamic>> items,
  ) {
    final buf = StringBuffer()
      ..writeln('${listMeta.name}${listMeta.isReusable ? ' (Reusable)' : ''}');
    final summary = summarizeItems(items);

    for (final item in items) {
      final done = _toBool(item['checked'] ?? item['completed'] ?? item['is_checked']);
      final qty = parseQuantity(item['quantity'] ?? item['qty'] ?? 1);
      final name = (item['name'] ?? item['title'] ?? 'Item').toString();
      final cat = (item['category'] ?? 'Other').toString();
      final lineCents = lineTotalCents(item);
      final pricePart =
          lineCents > 0 ? ' — \$${(lineCents / 100).toStringAsFixed(2)}' : '';
      buf.writeln('${done ? '[x]' : '[ ]'} ${qty}x $name ($cat)$pricePart');
    }

    buf.writeln(
      'Pending: \$${(summary.pendingCents / 100).toStringAsFixed(2)} | '
      'Total: \$${(summary.totalCents / 100).toStringAsFixed(2)}',
    );
    return buf.toString().trimRight();
  }

  static bool _toBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final v = value.toLowerCase();
      return v == 'true' || v == '1';
    }
    return false;
  }
}
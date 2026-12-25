import 'local_db.dart';

class ExpenseReport {
  final String currency;
  final int monthlyTotalCents;
  final int yearlyTotalCents;
  final int monthlyBudgetCents;
  final Map<String, int> categoryTotalsCents;
  final Map<String, int> categoryBudgetsCents;
  final List<int> last6MonthsCents;
  final List<String> last6MonthLabels;
  final int recurringCount;

  const ExpenseReport({
    required this.currency,
    required this.monthlyTotalCents,
    required this.yearlyTotalCents,
    required this.monthlyBudgetCents,
    required this.categoryTotalsCents,
    required this.categoryBudgetsCents,
    required this.last6MonthsCents,
    required this.last6MonthLabels,
    required this.recurringCount,
  });

  double get budgetRatio =>
      monthlyBudgetCents <= 0 ? 0.0 : monthlyTotalCents / monthlyBudgetCents;

  bool get isNearLimit => budgetRatio >= 0.8 && budgetRatio < 1.0;
  bool get isOverBudget => monthlyBudgetCents > 0 && budgetRatio >= 1.0;
}

class ExpenseAnalyticsService {
  static const List<String> categories = [
    'Food & Dining',
    'Groceries',
    'Housing',
    'Transit',
    'Utilities',
    'Subscriptions',
    'Shopping',
    'Health',
    'Entertainment',
    'Other',
  ];

  static const Map<String, String> currencySymbols = {
    'USD': '\$',
    'EUR': '€',
    'GBP': '£',
    'CAD': 'CA\$',
    'BDT': '৳',
  };

  static int toCents(Object? raw) {
    if (raw is int) return raw * 100;
    if (raw is double) return (raw * 100).round();

    final parsed = double.tryParse(raw?.toString() ?? '0') ?? 0.0;
    return (parsed * 100).round();
  }

  static String formatCents(int cents, String currencyCode) {
    final symbol = currencySymbols[currencyCode] ?? '$currencyCode ';
    final negative = cents < 0;
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final rem = (abs % 100).toString().padLeft(2, '0');

    return '${negative ? '-' : ''}$symbol$whole.$rem';
  }

  Future<ExpenseReport> buildReport({
    required List<Map<String, dynamic>> expenses,
    required String currency,
    required int monthlyBudgetCents,
    required Map<String, int> categoryBudgetsCents,
  }) async {
    final now = DateTime.now();

    int monthlyTotal = 0;
    int yearlyTotal = 0;
    int recurringCount = 0;

    final byCategory = <String, int>{};

    final monthBuckets = List<int>.filled(6, 0);

    final monthLabels = List<String>.generate(6, (idx) {
      final offset = 5 - idx;
      final d = DateTime(now.year, now.month - offset, 1);
      return '${d.month}/${d.year % 100}';
    });

    for (final e in expenses) {
      if (e['deleted_at'] != null || e['deleted'] == true) {
        continue;
      }

      final cents = toCents(e['amount']);

      final isRecurring =
          e['is_recurring'] == true ||
          (e['recurrence'] ?? 'none') != 'none';

      if (isRecurring) {
        recurringCount++;
      }

      final dt = _parseDate(
        e['spent_at'] ?? e['date'] ?? e['created_at'],
      );

      if (dt == null) continue;

      if (dt.year == now.year) {
        yearlyTotal += cents;

        if (dt.month == now.month) {
          monthlyTotal += cents;

          final cat = (e['category'] ?? 'Other').toString();
          byCategory[cat] = (byCategory[cat] ?? 0) + cents;
        }
      }

      final monthsDiff =
          (now.year - dt.year) * 12 + (now.month - dt.month);

      if (monthsDiff >= 0 && monthsDiff < 6) {
        monthBuckets[5 - monthsDiff] += cents;
      }
    }

    return ExpenseReport(
      currency: currency,
      monthlyTotalCents: monthlyTotal,
      yearlyTotalCents: yearlyTotal,
      monthlyBudgetCents: monthlyBudgetCents,
      categoryTotalsCents: byCategory,
      categoryBudgetsCents: categoryBudgetsCents,
      last6MonthsCents: monthBuckets,
      last6MonthLabels: monthLabels,
      recurringCount: recurringCount,
    );
  }

  Future<Map<String, dynamic>> loadBudgetConfig() async {
    try {
      final rows = await LocalDb.getRecords('expense_settings');

      if (rows.isNotEmpty) {
        return Map<String, dynamic>.from(rows.first);
      }
    } catch (_) {
      // Return default configuration if local settings cannot be loaded.
    }

    return <String, dynamic>{
      'currency': 'USD',
      'monthly_budget_cents': 0,
      'category_budgets_cents': <String, int>{},
    };
  }

  Future<void> saveBudgetConfig({
    required String currency,
    required int monthlyBudgetCents,
    required Map<String, int> categoryBudgetsCents,
  }) async {
    await LocalDb.upsertRecord(
      domain: 'expense_settings',
      localId: 'default',
      data: <String, dynamic>{
        'id': 'default',
        'currency': currency,
        'monthly_budget_cents': monthlyBudgetCents,
        'category_budgets_cents': categoryBudgetsCents,
      },
      syncStatus: 'synced',
    );
  }

  DateTime? _parseDate(Object? raw) {
    if (raw == null) return null;

    if (raw is int) {
      return DateTime.fromMillisecondsSinceEpoch(raw);
    }

    return DateTime.tryParse(raw.toString());
  }
}
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_colors.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/utils/money.dart';
import '../../core/utils/time.dart';
import '../../widgets/baytna_widgets.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late Future<_ReportData> _future;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() { super.initState(); _future = _load(); }

  String get _monthKey => '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';

  Future<_ReportData> _load() async {
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    if (householdId == null) return const _ReportData.empty();
    final result = await Future.wait<dynamic>([local.ledger(householdId), local.categories(householdId), local.budgets(householdId)]);
    return _ReportData(entries: result[0] as List<LedgerEntry>, categories: result[1] as List<Category>, budgets: result[2] as List<Budget>);
  }

  void _changeMonth(int delta) => setState(() { _month = DateTime(_month.year, _month.month + delta); _future = _load(); });

  @override
  Widget build(BuildContext context) => FutureBuilder<_ReportData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data ?? const _ReportData.empty();
          final entries = data.entries.where((item) => item.occurredAt.startsWith(_monthKey) && item.type != 'reversal' && !item.duplicateFlag).toList();
          final income = entries.where((item) => item.type == 'deposit').fold<int>(0, (sum, item) => sum + item.amountMinor);
          final expenses = entries.where((item) => item.type == 'expense').fold<int>(0, (sum, item) => sum + item.amountMinor);
          final ownPocket = entries.where((item) => item.type == 'expense' && item.payerSource == 'own_pocket').fold<int>(0, (sum, item) => sum + item.amountMinor);
          final categoryTotals = <String, int>{};
          for (final entry in entries.where((item) => item.type == 'expense')) categoryTotals[entry.categoryId ?? 'other'] = (categoryTotals[entry.categoryId ?? 'other'] ?? 0) + entry.amountMinor;
          final sorted = categoryTotals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          return RefreshIndicator(onRefresh: () async { setState(() => _future = _load()); await _future; }, child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 28), children: [
            Row(children: [IconButton(onPressed: () => _changeMonth(-1), icon: const Icon(Icons.chevron_right_rounded)), Expanded(child: Text(monthLabel(_monthKey), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))), IconButton(onPressed: () => _changeMonth(1), icon: const Icon(Icons.chevron_left_rounded))]),
            const SizedBox(height: 10),
            Row(children: [_Metric(label: 'الدخل', amount: income, color: AppColors.olive), const SizedBox(width: 8), _Metric(label: 'المصروف', amount: expenses, color: AppColors.tomato)]),
            const SizedBox(height: 8),
            Row(children: [_Metric(label: 'من الجيب', amount: ownPocket, color: AppColors.honey), const SizedBox(width: 8), _Metric(label: 'عدد الحركات', amount: entries.length, color: AppColors.partner, count: true)]),
            SectionTitle(title: 'المصروف حسب الفئة'),
            if (sorted.isEmpty) const BaytnaCard(child: EmptyState(icon: Icons.insights_outlined, title: 'مفيش بيانات للشهر ده', message: 'سجّل حركة أو اختار شهر تاني عشان التقرير يظهر.')) else BaytnaCard(child: Column(children: sorted.map((item) => _CategoryBar(name: data.categoryName(item.key) ?? 'تاني', amount: item.value, total: expenses)).toList())),
            SectionTitle(title: 'ملاحظات البيت'),
            BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('حركات مهمة: ${entries.where((item) => item.isImportant).length}'), const SizedBox(height: 8), Text('حركات استثنائية: ${entries.where((item) => item.isExceptional).length}'), const SizedBox(height: 8), Text('البيانات دي من SQLite المحلي، وبتتحدث بعد المزامنة.', style: const TextStyle(color: AppColors.muted, fontSize: 11))])),
            if (data.budgets.isNotEmpty) ...[SectionTitle(title: 'الميزانيات'), ...data.budgets.map((budget) => BaytnaCard(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12), child: Row(children: [Expanded(child: Text(data.categoryName(budget.categoryId) ?? 'كل المصروفات')), AmountText(budget.monthlyLimitMinor, currency: true, style: const TextStyle(fontWeight: FontWeight.w800))])) )],
          ]));
        },
      );
}

class _ReportData {
  const _ReportData({required this.entries, required this.categories, required this.budgets});
  const _ReportData.empty() : entries = const [], categories = const [], budgets = const [];
  final List<LedgerEntry> entries;
  final List<Category> categories;
  final List<Budget> budgets;
  String? categoryName(String? id) => categories.where((item) => item.id == id).firstOrNull?.nameAr;
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.amount, required this.color, this.count = false});
  final String label;
  final int amount;
  final Color color;
  final bool count;

  @override
  Widget build(BuildContext context) => Expanded(child: BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 11)), const SizedBox(height: 7), count ? Text('$amount', style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.w900)) : AmountText(amount, currency: true, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900))])));
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({required this.name, required this.amount, required this.total});
  final String name;
  final int amount;
  final int total;

  @override
  Widget build(BuildContext context) {
    final ratio = total == 0 ? 0.0 : amount / total;
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Row(children: [Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))), AmountText(amount, currency: false, style: const TextStyle(fontWeight: FontWeight.w800))]), const SizedBox(height: 7), ClipRRect(borderRadius: BorderRadius.circular(20), child: LinearProgressIndicator(value: ratio, minHeight: 8, color: AppColors.primary, backgroundColor: AppColors.surfaceStrong))]));
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

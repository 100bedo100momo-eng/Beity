import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_colors.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/utils/money.dart';
import '../../core/utils/time.dart';
import '../../widgets/baytna_widgets.dart';
import '../transactions/add_entry_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late Future<_HomeData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_HomeData> _load() async {
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    if (householdId == null) return const _HomeData.empty();
    final userId = await local.currentUserId() ?? '';
    final result = await Future.wait<dynamic>([
      local.household(householdId),
      local.ledger(householdId),
      local.bills(householdId),
      local.templates(householdId),
      local.categories(householdId),
      local.profile(userId),
    ]);
    return _HomeData(
      household: result[0] as Household?,
      entries: result[1] as List<LedgerEntry>,
      bills: result[2] as List<BillInstance>,
      templates: result[3] as List<BillTemplate>,
      categories: result[4] as List<Category>,
      profile: result[5] as Profile?,
    );
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _add(String type) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddEntryScreen(initialType: type)));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_HomeData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data ?? const _HomeData.empty();
          return RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 26), children: [
            _Header(data: data),
            const SizedBox(height: 16),
            _BalanceCard(data: data, arabicDigits: ref.watch(digitsProvider)),
            const SizedBox(height: 12),
            Row(children: [Expanded(child: _QuickAction(label: 'زود الخزينة', hint: 'دخل أو مرتب', icon: Icons.add_circle_outline_rounded, color: AppColors.olive, onTap: () => _add('deposit'))), const SizedBox(width: 10), Expanded(child: _QuickAction(label: 'سجّل مصروف', hint: 'في ضغطتين وخلاص', icon: Icons.remove_circle_outline_rounded, color: AppColors.primary, onTap: () => _add('expense')))]),
            SectionTitle(title: 'ملخص ${monthLabel(currentMonth())}', action: 'التفاصيل', onAction: () => widget.onNavigate(3)),
            _SummaryRow(data: data, arabicDigits: ref.watch(digitsProvider)),
            SectionTitle(title: 'الفواتير القريبة', action: 'كل الفواتير', onAction: () => widget.onNavigate(2)),
            if (data.bills.where((bill) => bill.status == 'pending').isEmpty)
              const BaytnaCard(child: EmptyState(icon: Icons.check_circle_outline_rounded, title: 'مفيش فواتير مستعجلة', message: 'لما فاتورة تقرب هتظهر هنا عند الاتنين.'))
            else
              ...data.bills.where((bill) => bill.status == 'pending').take(2).map((bill) {
                final template = data.templates.where((item) => item.id == bill.templateId).firstOrNull;
                return Padding(padding: const EdgeInsets.only(bottom: 9), child: BillTile(bill: bill, template: template ?? _fallbackTemplate(bill), onPay: () => widget.onNavigate(2)));
              }),
            SectionTitle(title: 'آخر حركة', action: 'افتح السجل', onAction: () => widget.onNavigate(1)),
            if (data.entries.isEmpty)
              const BaytnaCard(child: EmptyState(icon: Icons.receipt_long_outlined, title: 'لسه مفيش حركة', message: 'أول دخل أو مصروف هتسجله هيظهر هنا.'))
            else
              BaytnaCard(child: Column(children: data.entries.take(5).map((entry) => EntryTile(entry: entry, categoryName: data.categoryName(entry.categoryId), arabicDigits: ref.watch(digitsProvider))).toList())),
            const SizedBox(height: 12),
            const BaytnaCard(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.shield_outlined, color: AppColors.olive), SizedBox(width: 10), Expanded(child: Text('بياناتكم معاكم حتى من غير نت\nبنسجل على الموبايل الأول، ولما الشبكة ترجع بنبعت من غير تكرار.', style: TextStyle(color: AppColors.muted, fontSize: 11, height: 1.7)))])),
          ]));
        },
      );

  BillTemplate _fallbackTemplate(BillInstance bill) => BillTemplate(id: bill.templateId, householdId: bill.householdId, name: 'فاتورة', icon: 'receipt', startPeriod: bill.period, createdBy: '', createdAt: bill.createdAt, updatedAt: bill.createdAt);
}

class _HomeData {
  const _HomeData({required this.household, required this.entries, required this.bills, required this.templates, required this.categories, required this.profile});
  const _HomeData.empty() : household = null, entries = const [], bills = const [], templates = const [], categories = const [], profile = null;
  final Household? household;
  final List<LedgerEntry> entries;
  final List<BillInstance> bills;
  final List<BillTemplate> templates;
  final List<Category> categories;
  final Profile? profile;
  String? categoryName(String? id) => categories.where((item) => item.id == id).firstOrNull?.nameAr;
}

class _Header extends StatelessWidget {
  const _Header({required this.data});
  final _HomeData data;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'صباح الخير' : hour < 18 ? 'نهارك جميل' : 'مساء الخير';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$greeting يا ${data.profile?.displayName ?? 'صاحب البيت'}', style: const TextStyle(color: AppColors.muted, fontSize: 12)), const SizedBox(height: 4), Text('بيتنا مع بعض', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)), const SizedBox(height: 4), const Text('كل حاجة في مكانها، وكل قرش محسوب.', style: TextStyle(color: AppColors.muted, fontSize: 11))])), const CircleAvatar(radius: 25, backgroundColor: AppColors.surfaceStrong, child: Icon(Icons.home_rounded, color: AppColors.primary, size: 27))]);
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.data, required this.arabicDigits});
  final _HomeData data;
  final bool arabicDigits;

  @override
  Widget build(BuildContext context) {
    final balance = data.entries.where(_active).fold<int>(0, (sum, item) => sum + (item.type == 'deposit' ? item.amountMinor : (item.type == 'expense' ? -item.amountMinor : 0)));
    return Container(
      padding: const EdgeInsets.all(21),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('رصيد الخزينة', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 8),
          AmountText(balance, currency: true, arabicDigits: arabicDigits, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(balance >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded, color: balance >= 0 ? Colors.lightGreenAccent : Colors.orangeAccent, size: 18),
              const SizedBox(width: 5),
              Text(balance >= 0 ? 'الخزينة ماشية كويس' : 'راجعوا الرصيد سوا', style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  bool _active(LedgerEntry entry) => entry.type != 'reversal' && !entry.duplicateFlag;
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.label, required this.hint, required this.icon, required this.color, required this.onTap});
  final String label;
  final String hint;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(onTap: onTap, borderRadius: BorderRadius.circular(18), child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: color.withOpacity(.1), borderRadius: BorderRadius.circular(18)), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800)), const SizedBox(height: 4), Text(hint, style: const TextStyle(color: AppColors.muted, fontSize: 10))])), Icon(icon, color: color, size: 27)])));
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.data, required this.arabicDigits});
  final _HomeData data;
  final bool arabicDigits;

  @override
  Widget build(BuildContext context) {
    final month = currentMonth();
    final entries = data.entries.where((item) => item.occurredAt.startsWith(month) && !item.duplicateFlag && item.type != 'reversal');
    final income = entries.where((item) => item.type == 'deposit').fold<int>(0, (sum, item) => sum + item.amountMinor);
    final expenses = entries.where((item) => item.type == 'expense').fold<int>(0, (sum, item) => sum + item.amountMinor);
    return Row(children: [_SummaryCard(label: 'دخلنا', amount: income, color: AppColors.olive, arabicDigits: arabicDigits), const SizedBox(width: 8), _SummaryCard(label: 'صرفنا', amount: expenses, color: AppColors.tomato, arabicDigits: arabicDigits), const SizedBox(width: 8), _SummaryCard(label: 'الحركة', amount: entries.length, color: AppColors.honey, arabicDigits: arabicDigits, count: true)]);
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.label, required this.amount, required this.color, required this.arabicDigits, this.count = false});
  final String label;
  final int amount;
  final Color color;
  final bool arabicDigits;
  final bool count;

  @override
  Widget build(BuildContext context) => Expanded(child: BaytnaCard(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(count ? Icons.swap_vert_rounded : Icons.payments_outlined, color: color, size: 19), const SizedBox(height: 7), Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 10)), const SizedBox(height: 3), count ? Text('$amount', style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.w900)) : AmountText(amount, currency: false, arabicDigits: arabicDigits, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w900))])));
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_colors.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/money.dart';
import '../../core/utils/time.dart';
import '../../widgets/baytna_widgets.dart';
import '../transactions/add_entry_screen.dart';

class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  late Future<_BillData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_BillData> _load() async {
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    if (householdId == null) return const _BillData.empty();
    final result = await Future.wait<dynamic>([local.bills(householdId), local.templates(householdId), local.categories(householdId)]);
    final data = _BillData(bills: result[0] as List<BillInstance>, templates: result[1] as List<BillTemplate>, categories: result[2] as List<Category>);
    final notifications = ref.read(notificationsProvider);
    if (notifications != null) await notifications.scheduleBills(data.bills, data.templates);
    return data;
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _pay(BillInstance bill) async {
    await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => AddEntryScreen(initialType: 'expense', billInstance: bill)));
    if (mounted) await _refresh();
  }

  Future<void> _newTemplate() async {
    final result = await showDialog<BillTemplate>(context: context, builder: (context) => _TemplateDialog(categories: const []));
    if (result == null) return;
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    final userId = await local.currentUserId();
    if (householdId == null || userId == null) return;
    final item = BillTemplate(id: result.id, householdId: householdId, name: result.name, icon: result.icon, categoryId: result.categoryId, dueDay: result.dueDay, dueLastDay: result.dueLastDay, remindDaysBefore: result.remindDaysBefore, estimatedAmountMinor: result.estimatedAmountMinor, defaultPayerSource: result.defaultPayerSource, active: true, startPeriod: '${currentMonth()}-01', createdBy: userId, createdAt: nowIso(), updatedAt: nowIso());
    await local.upsertTemplate(item);
    await local.enqueueUpsert('bill_templates', item.id, item.toJson(), operation: 'insert', baseVersion: item.version);
    unawaited(ref.read(syncServiceProvider).syncNow());
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_BillData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data ?? const _BillData.empty();
          final pending = data.bills.where((bill) => bill.status == 'pending').toList();
          final paid = data.bills.where((bill) => bill.status != 'pending').toList();
          return RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 28), children: [
            Row(children: [const Expanded(child: Text('الفواتير والتذكيرات', style: TextStyle(color: AppColors.muted))), FilledButton.icon(onPressed: _newTemplate, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('فاتورة'))]),
            const SizedBox(height: 7),
            const Text('التذكير بيتظبط على الجهاز ويشتغل حتى لو النت فصل.', style: TextStyle(color: AppColors.muted, fontSize: 11)),
            SectionTitle(title: 'قريبة أو مستنية الدفع'),
            if (pending.isEmpty) const BaytnaCard(child: EmptyState(icon: Icons.event_available_rounded, title: 'كله مدفوع', message: 'لما تضيف فاتورة دورية هتظهر هنا قبل ميعادها.')) else ...pending.map((bill) { final template = data.templateFor(bill.templateId); return Padding(padding: const EdgeInsets.only(bottom: 9), child: BillTile(bill: bill, template: template ?? data.fallback(bill), onPay: () => _pay(bill))); }),
            if (paid.isNotEmpty) ...[SectionTitle(title: 'اللي اتدفع'), ...paid.map((bill) { final template = data.templateFor(bill.templateId); return Padding(padding: const EdgeInsets.only(bottom: 9), child: BillTile(bill: bill, template: template ?? data.fallback(bill))); })],
          ]));
        },
      );
}

class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({required this.categories});
  final List<Category> categories;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _day = TextEditingController(text: '1');
  int _remind = 3;

  @override
  void dispose() { _name.dispose(); _amount.dispose(); _day.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('فاتورة دورية'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم الفاتورة', prefixIcon: Icon(Icons.receipt_long_outlined))), const SizedBox(height: 12), TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'المبلغ المتوقع', suffixText: 'جنيه')), const SizedBox(height: 12), TextField(controller: _day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'يوم الاستحقاق (1 إلى 31)')), const SizedBox(height: 12), DropdownButtonFormField<int>(value: _remind, items: const [DropdownMenuItem(value: 0, child: Text('من غير تذكير')), DropdownMenuItem(value: 1, child: Text('قبلها بيوم')), DropdownMenuItem(value: 3, child: Text('قبلها بـ ٣ أيام')), DropdownMenuItem(value: 7, child: Text('قبلها بأسبوع'))], onChanged: (value) => setState(() => _remind = value ?? 3), decoration: const InputDecoration(labelText: 'التذكير'))])),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () { final name = _name.text.trim(); final day = int.tryParse(_day.text) ?? 0; if (name.isEmpty || day < 1 || day > 31) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اكتب اسم ويوم صحيح'))); return; } Navigator.pop(context, BillTemplate(id: newId(), householdId: '', name: name, icon: 'receipt', dueDay: day, estimatedAmountMinor: parseMinor(_amount.text) == 0 ? null : parseMinor(_amount.text), startPeriod: '', createdBy: '', createdAt: '', updatedAt: '', remindDaysBefore: _remind)); }, child: const Text('أضف'))],
      );
}

class _BillData {
  const _BillData({required this.bills, required this.templates, required this.categories});
  const _BillData.empty() : bills = const [], templates = const [], categories = const [];
  final List<BillInstance> bills;
  final List<BillTemplate> templates;
  final List<Category> categories;
  BillTemplate? templateFor(String id) => templates.where((item) => item.id == id).firstOrNull;
  BillTemplate fallback(BillInstance bill) => BillTemplate(id: bill.templateId, householdId: bill.householdId, name: 'فاتورة', icon: 'receipt', startPeriod: bill.period, createdBy: '', createdAt: bill.createdAt, updatedAt: bill.createdAt);
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

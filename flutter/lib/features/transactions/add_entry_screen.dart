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

class AddEntryScreen extends ConsumerStatefulWidget {
  const AddEntryScreen({super.key, this.initialType = 'expense', this.billInstance});
  final String initialType;
  final BillInstance? billInstance;

  @override
  ConsumerState<AddEntryScreen> createState() => _AddEntryScreenState();
}

class _AddEntryScreenState extends ConsumerState<AddEntryScreen> {
  late String _type;
  String? _categoryId;
  String _payerSource = 'fund';
  String _date = cairoDateInput();
  bool _exceptional = false;
  bool _important = false;
  bool _saving = false;
  String? _error;
  late final Future<List<Category>> _categoriesFuture;
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _type = widget.initialType == 'deposit' ? 'deposit' : 'expense';
    _categoriesFuture = _loadCategories();
  }

  Future<List<Category>> _loadCategories() async {
    final id = await ref.read(localRepositoryProvider).currentHouseholdId();
    return id == null ? [] : ref.read(localRepositoryProvider).categories(id);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final parsed = DateTime.tryParse(_date) ?? DateTime.now();
    final selected = await showDatePicker(context: context, initialDate: parsed, firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 1)), helpText: 'اختار تاريخ الحركة');
    if (selected != null) setState(() => _date = '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}');
  }

  Future<void> _save() async {
    final amount = parseMinor(_amount.text);
    if (amount <= 0) { setState(() => _error = 'اكتب مبلغ أكبر من صفر'); return; }
    if (_categoryId == null) { setState(() => _error = 'اختار الفئة عشان نرتّب الحركة'); return; }
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    final authorId = await local.currentUserId();
    if (householdId == null || authorId == null) { setState(() => _error = 'اربط حسابك ببيت الأول'); return; }
    final household = await local.household(householdId);
    if (household != null && amount > household.largeAmountMinor) {
      final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('المبلغ كبير شوية'), content: Text('المبلغ أكبر من ${formatMinor(household.largeAmountMinor)} جنيه. متأكد إنك عايز تحفظه؟'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('متأكد'))])) ?? false;
      if (!approved) return;
    }
    setState(() { _saving = true; _error = null; });
    final now = nowIso();
    final entry = LedgerEntry(
      id: newId(), householdId: householdId, authorId: authorId, type: _type, amountMinor: amount,
      categoryId: _categoryId, note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      payerSource: _type == 'deposit' ? 'fund' : _payerSource, isExceptional: _exceptional, isImportant: _important,
      occurredAt: occurredAtForDate(_date), createdAtDevice: now, tzOffsetMinutes: cairoOffsetMinutes(),
      billInstanceId: widget.billInstance?.id,
    );
    try {
      await local.saveLedger(entry);
      if (widget.billInstance != null) {
        final bill = widget.billInstance!;
        await local.upsertBill(BillInstance(id: bill.id, templateId: bill.templateId, householdId: bill.householdId, period: bill.period, dueDate: bill.dueDate, status: 'paid', entryId: entry.id, paidBy: authorId, paidAt: now, createdAt: bill.createdAt));
      }
      unawaited(ref.read(syncServiceProvider).syncNow());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = 'اتحفظ محليًا لكن حصلت مشكلة: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_type == 'deposit' ? 'زود الخزينة' : 'سجّل مصروف', style: const TextStyle(fontWeight: FontWeight.w800))),
        body: FutureBuilder<List<Category>>(
          future: _categoriesFuture,
          builder: (context, snapshot) {
            final all = snapshot.data ?? const <Category>[];
            final categories = all.where((item) => !item.isArchived && item.kind == (_type == 'deposit' ? 'income' : 'expense')).toList();
            _categoryId ??= categories.isEmpty ? null : categories.first.id;
            return ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 30), children: [
              SegmentedButton<String>(segments: const [ButtonSegment(value: 'expense', label: Text('مصروف'), icon: Icon(Icons.arrow_upward_rounded)), ButtonSegment(value: 'deposit', label: Text('دخل'), icon: Icon(Icons.arrow_downward_rounded))], selected: {_type}, onSelectionChanged: (value) => setState(() { _type = value.first; _categoryId = null; })),
              const SizedBox(height: 20),
              BaytnaCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('المبلغ بالقروش محفوظ كرقم صحيح', style: TextStyle(color: AppColors.muted, fontSize: 11)),
                const SizedBox(height: 7),
                TextField(controller: _amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900), decoration: const InputDecoration(hintText: '0.00', suffixText: 'جنيه', border: InputBorder.none, filled: false)),
              ])),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(value: _categoryId, items: categories.map((item) => DropdownMenuItem(value: item.id, child: Text(item.nameAr))).toList(), onChanged: (value) => setState(() => _categoryId = value), decoration: const InputDecoration(labelText: 'الفئة', prefixIcon: Icon(Icons.category_outlined)), hint: Text(categories.isEmpty ? 'مفيش فئات محفوظة' : 'اختار الفئة')),
              if (_type == 'expense') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(value: _payerSource, items: const [DropdownMenuItem(value: 'fund', child: Text('من الخزينة')), DropdownMenuItem(value: 'own_pocket', child: Text('من جيبي'))], onChanged: (value) => setState(() => _payerSource = value ?? 'fund'), decoration: const InputDecoration(labelText: 'اتدفع منين؟', prefixIcon: Icon(Icons.account_balance_wallet_outlined))),
              ],
              const SizedBox(height: 12),
              TextField(controller: _note, maxLength: 500, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)', prefixIcon: Icon(Icons.notes_rounded))),
              const SizedBox(height: 4),
              ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.calendar_today_outlined), title: const Text('تاريخ الحركة'), subtitle: Text(_date), trailing: const Icon(Icons.chevron_left_rounded), onTap: _chooseDate),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: _important, onChanged: (value) => setState(() => _important = value), title: const Text('مهمة'), subtitle: const Text('تظهر بوضوح في التقارير'), secondary: const Icon(Icons.star_border_rounded)),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: _exceptional, onChanged: (value) => setState(() => _exceptional = value), title: const Text('استثنائية'), subtitle: const Text('مش من المصاريف المعتادة'), secondary: const Icon(Icons.flag_outlined)),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: AppColors.tomato, height: 1.5))),
              FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_rounded), label: Text(_saving ? 'بنسجل...' : 'احفظ على الموبايل')),
              const SizedBox(height: 8),
              const Text('الحفظ محلي أولًا. لو النت قاطع، الحركة هتفضل ظاهرة وتتبعث تلقائيًا بعدين.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 10, height: 1.6)),
            ]);
          },
        ),
      );
}

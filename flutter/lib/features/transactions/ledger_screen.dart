import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_colors.dart';
import '../../core/models/models.dart';
import '../../core/providers.dart';
import '../../data/remote/sync_service.dart';
import '../../widgets/baytna_widgets.dart';
import 'add_entry_screen.dart';

class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key});

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  late Future<_LedgerData> _future;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_LedgerData> _load() async {
    final local = ref.read(localRepositoryProvider);
    final householdId = await local.currentHouseholdId();
    if (householdId == null) return const _LedgerData.empty();
    final result = await Future.wait<dynamic>([local.ledger(householdId), local.categories(householdId)]);
    return _LedgerData(entries: result[0] as List<LedgerEntry>, categories: result[1] as List<Category>);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _add(String type) async {
    await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => AddEntryScreen(initialType: type)));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_LedgerData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data ?? const _LedgerData.empty();
          final filtered = data.entries.where((item) => _filter == 'all' || (_filter == 'income' ? item.type == 'deposit' : item.type == 'expense')).toList();
          return Stack(children: [RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 100), children: [
            ValueListenableBuilder(valueListenable: ref.watch(syncServiceProvider).snapshot, builder: (context, sync, _) => Row(children: [Text('${data.entries.length} حركة', style: const TextStyle(color: AppColors.muted, fontSize: 12)), const Spacer(), if (sync.pending > 0) SyncPill(label: '${sync.pending} مستنية', color: sync.status == SyncStatus.needsReview ? AppColors.tomato : AppColors.honey, onTap: () => ref.read(syncServiceProvider).syncNow())])),
            const SizedBox(height: 12),
            SegmentedButton<String>(segments: const [ButtonSegment(value: 'all', label: Text('الكل')), ButtonSegment(value: 'income', label: Text('دخل')), ButtonSegment(value: 'expense', label: Text('مصروف'))], selected: {_filter}, onSelectionChanged: (value) => setState(() => _filter = value.first)),
            const SizedBox(height: 14),
            if (filtered.isEmpty)
              const BaytnaCard(child: EmptyState(icon: Icons.receipt_long_outlined, title: 'السجل فاضي', message: 'ابدأ بتسجيل دخل أو مصروف، وهيفضل ظاهر حتى من غير نت.'))
            else
              BaytnaCard(
                child: Column(
                  children: filtered
                      .map((entry) => EntryTile(
                            entry: entry,
                            categoryName: data.categoryName(entry.categoryId),
                            arabicDigits: ref.watch(digitsProvider),
                            onTap: () => _showEntry(entry, data.categoryName(entry.categoryId)),
                          ))
                      .toList(),
                ),
              ),
          ])), PositionedDirectional(bottom: 18, end: 18, child: FloatingActionButton.extended(onPressed: () => _add('expense'), icon: const Icon(Icons.add_rounded), label: const Text('حركة جديدة')))]);
        },
      );

  void _showEntry(LedgerEntry entry, String? category) => showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(22, 6, 22, 28), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(entry.type == 'deposit' ? 'دخل' : 'مصروف', style: const TextStyle(color: AppColors.muted)), const SizedBox(height: 5), AmountText(entry.type == 'deposit' ? entry.amountMinor : -entry.amountMinor, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)), const SizedBox(height: 12), Text(entry.note ?? category ?? 'من غير ملاحظة', style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 6), Text('التاريخ: ${entry.occurredAt.substring(0, entry.occurredAt.length > 10 ? 10 : entry.occurredAt.length)}'), const SizedBox(height: 6), Text(entry.syncState == 'sent' ? 'متزامن مع البيت' : entry.syncState == 'needs_review' ? 'محتاج مراجعة' : 'محفوظ محليًا ومستني المزامنة', style: const TextStyle(color: AppColors.muted, fontSize: 12))]))));
}

class _LedgerData {
  const _LedgerData({required this.entries, required this.categories});
  const _LedgerData.empty() : entries = const [], categories = const [];
  final List<LedgerEntry> entries;
  final List<Category> categories;
  String? categoryName(String? id) => categories.where((item) => item.id == id).firstOrNull?.nameAr;
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

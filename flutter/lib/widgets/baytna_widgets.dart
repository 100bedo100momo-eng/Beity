import 'package:flutter/material.dart';

import '../core/config/app_colors.dart';
import '../core/models/models.dart';
import '../core/utils/money.dart';

class BaytnaMark extends StatelessWidget {
  const BaytnaMark({super.key, this.size = 54});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(size * .32)),
        child: Icon(Icons.home_rounded, color: Colors.white, size: size * .58),
      );
}

class BaytnaCard extends StatelessWidget {
  const BaytnaCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(color: color, child: Padding(padding: padding, child: child));
}

class AmountText extends StatelessWidget {
  const AmountText(this.minor, {super.key, this.style, this.currency = true, this.arabicDigits = false});
  final int minor;
  final TextStyle? style;
  final bool currency;
  final bool arabicDigits;

  @override
  Widget build(BuildContext context) => Text(formatMinor(minor, currency: currency, arabicDigits: arabicDigits), style: style);
}

class SyncPill extends StatelessWidget {
  const SyncPill({super.key, required this.label, required this.color, this.onTap});
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(30),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(30)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.sync_rounded, size: 14, color: color), const SizedBox(width: 5), Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600))]),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Row(children: [Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)), const Spacer(), if (action != null) TextButton(onPressed: onAction, child: Text(action!))]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 45, color: AppColors.primary.withValues(alpha: .55)), const SizedBox(height: 12), Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 6), Text(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.7)), if (action != null) ...[const SizedBox(height: 18), action!]],
          ),
        ),
      );
}

class EntryTile extends StatelessWidget {
  const EntryTile({super.key, required this.entry, this.categoryName, this.onTap, this.arabicDigits = false});
  final LedgerEntry entry;
  final String? categoryName;
  final VoidCallback? onTap;
  final bool arabicDigits;

  @override
  Widget build(BuildContext context) {
    final deposit = entry.type == 'deposit';
    final color = deposit ? AppColors.olive : AppColors.tomato;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      leading: CircleAvatar(backgroundColor: color.withValues(alpha: .12), foregroundColor: color, child: Icon(deposit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 19)),
      title: Text(entry.note?.isNotEmpty == true ? entry.note! : (categoryName ?? (deposit ? 'دخل' : 'مصروف')), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(categoryName ?? _date(entry.occurredAt), style: const TextStyle(color: AppColors.muted, fontSize: 11)),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [AmountText(deposit ? entry.amountMinor : -entry.amountMinor, currency: false, arabicDigits: arabicDigits, style: TextStyle(fontWeight: FontWeight.w800, color: color)), Text(entry.syncState == 'sent' ? 'متزامن' : entry.syncState == 'needs_review' ? 'محتاج مراجعة' : 'مستني النت', style: const TextStyle(fontSize: 9, color: AppColors.muted))]),
    );
  }

  String _date(String value) => value.length >= 10 ? value.substring(0, 10) : value;
}

class BillTile extends StatelessWidget {
  const BillTile({super.key, required this.bill, required this.template, this.onPay});
  final BillInstance bill;
  final BillTemplate template;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final paid = bill.status == 'paid';
    return BaytnaCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        CircleAvatar(backgroundColor: (paid ? AppColors.olive : AppColors.honey).withValues(alpha: .15), foregroundColor: paid ? AppColors.olive : AppColors.honey, child: Icon(paid ? Icons.check_rounded : Icons.receipt_long_rounded, size: 20)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(template.name, style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 4), Text('استحقاق ${bill.dueDate}', style: const TextStyle(color: AppColors.muted, fontSize: 11))])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [if (template.estimatedAmountMinor != null) AmountText(template.estimatedAmountMinor!, currency: false, style: const TextStyle(fontWeight: FontWeight.w800)), if (!paid) ...[const SizedBox(height: 5), OutlinedButton(onPressed: onPay, style: OutlinedButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5)), child: const Text('دفع', style: TextStyle(fontSize: 11)))] else const Text('مدفوعة', style: TextStyle(color: AppColors.olive, fontSize: 11))]),
      ]),
    );
  }
}

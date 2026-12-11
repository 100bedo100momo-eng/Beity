import '../../core/models/models.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/time.dart';
import 'local_repository.dart';

class DemoDataSeeder {
  static const userId = '10000000-0000-4000-8000-000000000001';
  static const householdId = '20000000-0000-4000-8000-000000000001';
  static const categoryFood = '30000000-0000-4000-8000-000000000001';
  static const categoryBills = '30000000-0000-4000-8000-000000000002';
  static const categoryIncome = '30000000-0000-4000-8000-000000000003';

  static Future<void> seed(LocalRepository local) async {
    await local.setContext(userId: userId, householdId: householdId);
    if (await local.profile(userId) == null) {
      final now = nowIso();
      await local.upsertProfile(const Profile(id: userId, displayName: 'أحمد', avatarKey: 'a1', createdAt: '2025-01-01T00:00:00Z', updatedAt: '2025-01-01T00:00:00Z'));
      await local.upsertHousehold(const Household(id: householdId, name: 'بيتنا', status: 'active', createdBy: userId, createdAt: '2025-01-01T00:00:00Z'));
      await local.replaceMemberships(householdId, const [Membership(id: '40000000-0000-4000-8000-000000000001', userId: userId, householdId: householdId, colorSlot: 1, joinedAt: '2025-01-01T00:00:00Z')]);
      await local.upsertCategory(const Category(id: categoryFood, key: 'food', nameAr: 'أكل وطلبات', nameEn: 'Food', icon: 'restaurant', kind: 'expense', sortOrder: 1));
      await local.upsertCategory(const Category(id: categoryBills, key: 'bills', nameAr: 'فواتير', nameEn: 'Bills', icon: 'receipt_long', kind: 'expense', sortOrder: 2));
      await local.upsertCategory(const Category(id: categoryIncome, key: 'income', nameAr: 'دخل', nameEn: 'Income', icon: 'payments', kind: 'income', sortOrder: 1));
      await local.saveLedger(LedgerEntry(id: '50000000-0000-4000-8000-000000000001', householdId: householdId, authorId: userId, type: 'deposit', amountMinor: 1850000, categoryId: categoryIncome, note: 'دخل الشهر', occurredAt: now, createdAtDevice: now, syncState: 'sent'), enqueue: false);
      await local.saveLedger(LedgerEntry(id: '50000000-0000-4000-8000-000000000002', householdId: householdId, authorId: userId, type: 'expense', amountMinor: 24750, categoryId: categoryFood, note: 'مشتريات البيت', occurredAt: now, createdAtDevice: now, syncState: 'sent'), enqueue: false);
      await local.upsertTemplate(BillTemplate(id: '60000000-0000-4000-8000-000000000001', householdId: householdId, name: 'اشتراك الإنترنت', icon: 'wifi', categoryId: categoryBills, dueDay: 15, estimatedAmountMinor: 45000, startPeriod: currentMonth() + '-01', createdBy: userId, createdAt: now, updatedAt: now));
      await local.upsertBill(BillInstance(id: deterministicBillId('60000000-0000-4000-8000-000000000001', currentMonth()), templateId: '60000000-0000-4000-8000-000000000001', householdId: householdId, period: currentMonth() + '-01', dueDate: '${currentMonth()}-15', status: 'pending', createdAt: now));
    }
  }
}

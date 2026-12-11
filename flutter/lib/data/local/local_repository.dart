import 'dart:convert';

import '../../core/db/local_database.dart';
import '../../core/models/models.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/time.dart';

class LocalOutbox {
  const LocalOutbox({
    required this.id,
    required this.table,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.baseVersion,
    required this.status,
    required this.attempts,
    required this.nextAttemptAt,
    required this.error,
    required this.createdAt,
  });

  final String id;
  final String table;
  final String entityId;
  final String operation;
  final JsonMap payload;
  final int? baseVersion;
  final String status;
  final int attempts;
  final String nextAttemptAt;
  final String? error;
  final String createdAt;

  factory LocalOutbox.fromRow(Map<String, Object?> row) => LocalOutbox(
        id: '${row['id']}',
        table: '${row['table_name']}',
        entityId: '${row['entity_id']}',
        operation: '${row['operation']}',
        payload: asMap(row['payload_json']),
        baseVersion: row['base_version'] == null ? null : asInt(row['base_version']),
        status: '${row['status'] ?? 'pending'}',
        attempts: asInt(row['attempts']),
        nextAttemptAt: '${row['next_attempt_at'] ?? ''}',
        error: asString(row['error']),
        createdAt: '${row['created_at'] ?? ''}',
      );
}

class LocalRepository {
  LocalRepository(this.db);
  final DriftLocalDatabase db;

  Future<String?> currentUserId() => db.metaValue('user-id');
  Future<String?> currentHouseholdId() => db.metaValue('household-id');

  Future<void> setContext({required String userId, String? householdId}) async {
    await db.setMeta('user-id', userId);
    if (householdId == null || householdId.isEmpty) {
      await db.deleteMeta('household-id');
    } else {
      await db.setMeta('household-id', householdId);
    }
  }

  Future<List<LedgerEntry>> ledger(String householdId) async {
    final rows = await db.select('SELECT * FROM ledger_entries WHERE household_id = ? ORDER BY occurred_at DESC, created_at_device DESC', [householdId]);
    return rows.map((row) => LedgerEntry.fromJson(Map<String, dynamic>.from(row), localState: '${row['sync_state'] ?? 'sent'}')).toList();
  }

  Future<void> saveLedger(LedgerEntry item, {bool enqueue = true}) async {
    await db.execute('''INSERT OR REPLACE INTO ledger_entries(
      id,household_id,author_id,type,amount_minor,category_id,note,payer_source,
      is_exceptional,is_important,occurred_at,created_at_device,tz_offset_minutes,
      server_received_at,clock_skew_flag,duplicate_flag,reverses_entry_id,bill_instance_id,
      goal_id,settled_user_id,splits,attachment_path,sync_state
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [
      item.id, item.householdId, item.authorId, item.type, item.amountMinor, item.categoryId,
      item.note, item.payerSource, item.isExceptional ? 1 : 0, item.isImportant ? 1 : 0,
      item.occurredAt, item.createdAtDevice, item.tzOffsetMinutes, item.serverReceivedAt,
      item.clockSkewFlag ? 1 : 0, item.duplicateFlag ? 1 : 0, item.reversesEntryId,
      item.billInstanceId, item.goalId, item.settledUserId,
      item.splits == null ? null : jsonEncode(item.splits), item.attachmentPath,
      item.syncState,
    ]);
    if (enqueue) await enqueueUpsert('ledger_entries', item.id, item.toJson(), operation: 'insert');
  }

  Future<void> markLedgerState(String id, String state) => db.execute('UPDATE ledger_entries SET sync_state = ? WHERE id = ?', [state, id]);

  Future<List<Household>> households() async => (await db.select('SELECT * FROM households ORDER BY created_at DESC')).map((row) => Household.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<Household?> household(String id) async {
    final rows = await db.select('SELECT * FROM households WHERE id = ? LIMIT 1', [id]);
    return rows.isEmpty ? null : Household.fromJson(Map<String, dynamic>.from(rows.first));
  }

  Future<void> upsertHousehold(Household item) => db.execute('''INSERT OR REPLACE INTO households(id,name,status,currency,timezone,large_amount_minor,created_by,created_at,closed_at) VALUES(?,?,?,?,?,?,?,?,?)''', [
        item.id, item.name, item.status, item.currency, item.timezone, item.largeAmountMinor, item.createdBy, item.createdAt, item.closedAt,
      ]);

  Future<List<Category>> categories(String householdId) async {
    final rows = await db.select('SELECT * FROM categories WHERE household_id IS NULL OR household_id = ? ORDER BY sort_order, name_ar', [householdId]);
    return rows.map((row) => Category.fromJson(Map<String, dynamic>.from(row))).toList();
  }

  Future<void> upsertCategory(Category item) => db.execute('''INSERT OR REPLACE INTO categories(id,household_id,key,name_ar,name_en,icon,kind,sort_order,is_archived) VALUES(?,?,?,?,?,?,?,?,?)''', [
        item.id, item.householdId, item.key, item.nameAr, item.nameEn, item.icon, item.kind, item.sortOrder, item.isArchived ? 1 : 0,
      ]);

  Future<List<Profile>> profilesFor(List<String> ids) async {
    if (ids.isEmpty) return [];
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.select('SELECT * FROM profiles WHERE id IN ($placeholders)', ids);
    return rows.map((row) => Profile.fromJson(Map<String, dynamic>.from(row))).toList();
  }

  Future<Profile?> profile(String id) async {
    final values = await profilesFor([id]);
    return values.isEmpty ? null : values.first;
  }

  Future<void> upsertProfile(Profile item) => db.execute('''INSERT OR REPLACE INTO profiles(id,display_name,avatar_key,locale,theme,digits,hide_amounts_in_push,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?)''', [
        item.id, item.displayName, item.avatarKey, item.locale, item.theme, item.digits, item.hideAmountsInPush ? 1 : 0, item.createdAt, item.updatedAt,
      ]);

  Future<void> updateProfile(Profile item) async {
    await upsertProfile(item);
    await enqueueUpsert('profiles', item.id, {
      'id': item.id,
      'display_name': item.displayName,
      'avatar_key': item.avatarKey,
      'locale': item.locale,
      'theme': item.theme,
      'digits': item.digits,
      'hide_amounts_in_push': item.hideAmountsInPush,
    }, operation: 'update');
  }

  Future<List<Membership>> memberships(String householdId) async => (await db.select('SELECT * FROM memberships WHERE household_id = ? AND left_at IS NULL ORDER BY color_slot', [householdId])).map((row) => Membership.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<void> replaceMemberships(String householdId, List<Membership> items) async {
    if (householdId.isEmpty) return;
    await db.transaction(() async {
      await db.execute('DELETE FROM memberships WHERE household_id = ?', [householdId]);
      for (final item in items) {
        await db.execute('''INSERT OR REPLACE INTO memberships(id,user_id,household_id,color_slot,joined_at,left_at) VALUES(?,?,?,?,?,?)''', [
          item.id, item.userId, item.householdId, item.colorSlot, item.joinedAt, item.leftAt,
        ]);
      }
    });
  }

  Future<void> upsertMembership(Membership item) => db.execute('''INSERT OR REPLACE INTO memberships(id,user_id,household_id,color_slot,joined_at,left_at) VALUES(?,?,?,?,?,?)''', [
        item.id, item.userId, item.householdId, item.colorSlot, item.joinedAt, item.leftAt,
      ]);

  Future<List<BillTemplate>> templates(String householdId) async {
    final rows = await db.select('SELECT * FROM bill_templates WHERE household_id = ? ORDER BY created_at', [householdId]);
    return rows.map((row) => BillTemplate.fromJson(Map<String, dynamic>.from(row))).toList();
  }

  Future<void> upsertTemplate(BillTemplate item) => db.execute('''INSERT OR REPLACE INTO bill_templates(id,household_id,name,icon,category_id,due_day,due_last_day,remind_days_before,estimated_amount_minor,default_payer_source,active,start_period,created_by,created_at,updated_at,version) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [
        item.id, item.householdId, item.name, item.icon, item.categoryId, item.dueDay, item.dueLastDay ? 1 : 0, item.remindDaysBefore, item.estimatedAmountMinor, item.defaultPayerSource, item.active ? 1 : 0, item.startPeriod, item.createdBy, item.createdAt, item.updatedAt, item.version,
      ]);

  Future<List<BillInstance>> bills(String householdId) async {
    final rows = await db.select('SELECT * FROM bill_instances WHERE household_id = ? ORDER BY due_date', [householdId]);
    return rows.map((row) => BillInstance.fromJson(Map<String, dynamic>.from(row))).toList();
  }

  Future<void> upsertBill(BillInstance item) => db.execute('''INSERT OR REPLACE INTO bill_instances(id,template_id,household_id,period,due_date,status,entry_id,paid_by,paid_at,created_at) VALUES(?,?,?,?,?,?,?,?,?,?)''', [
        item.id, item.templateId, item.householdId, item.period, item.dueDate, item.status, item.entryId, item.paidBy, item.paidAt, item.createdAt,
      ]);

  Future<List<Budget>> budgets(String householdId) async => (await db.select('SELECT * FROM budgets WHERE household_id = ? ORDER BY updated_at DESC')).map((row) => Budget.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<void> upsertBudget(Budget item) => db.execute('''INSERT OR REPLACE INTO budgets(id,household_id,category_id,monthly_limit_minor,updated_at,version) VALUES(?,?,?,?,?,?)''', [
        item.id, item.householdId, item.categoryId, item.monthlyLimitMinor, item.updatedAt, item.version,
      ]);

  Future<List<Goal>> goals(String householdId) async => (await db.select('SELECT * FROM goals WHERE household_id = ? ORDER BY archived, updated_at DESC')).map((row) => Goal.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<void> upsertGoal(Goal item) => db.execute('''INSERT OR REPLACE INTO goals(id,household_id,name,icon,target_minor,deadline,archived,created_by,created_at,updated_at,version) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''', [
        item.id, item.householdId, item.name, item.icon, item.targetMinor, item.deadline, item.archived ? 1 : 0, item.createdBy, item.createdAt, item.updatedAt, item.version,
      ]);

  Future<List<NotificationItem>> notifications(String userId) async => (await db.select('SELECT * FROM notifications WHERE recipient_id = ? ORDER BY created_at DESC LIMIT 200', [userId])).map((row) => NotificationItem.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<void> upsertNotification(NotificationItem item) => db.execute('''INSERT OR REPLACE INTO notifications(id,household_id,recipient_id,kind,entry_id,payload,occurred_at,created_at,read_at) VALUES(?,?,?,?,?,?,?,?,?)''', [
        item.id, item.householdId, item.recipientId, item.kind, item.entryId, jsonEncode(item.payload), item.occurredAt, item.createdAt, item.readAt,
      ]);

  Future<void> markNotificationRead(NotificationItem item) async {
    await db.execute('UPDATE notifications SET read_at = ? WHERE id = ?', [nowIso(), item.id]);
    await enqueueUpsert('notifications', item.id, {'id': item.id, 'read_at': nowIso()}, operation: 'update');
  }

  Future<List<CommentItem>> comments(String householdId) async => (await db.select('SELECT * FROM entry_comments WHERE household_id = ? ORDER BY created_at_device DESC', [householdId])).map((row) => CommentItem.fromJson(Map<String, dynamic>.from(row))).toList();

  Future<void> upsertComment(CommentItem item) => db.execute('''INSERT OR REPLACE INTO entry_comments(id,entry_id,household_id,author_id,body,created_at_device,server_received_at) VALUES(?,?,?,?,?,?,?)''', [
        item.id, item.entryId, item.householdId, item.authorId, item.body, item.createdAtDevice, item.serverReceivedAt,
      ]);

  Future<void> addComment(CommentItem item) async {
    await upsertComment(item);
    await enqueueUpsert('entry_comments', item.id, item.toJson(), operation: 'insert');
  }

  Future<void> enqueueUpsert(String table, String entityId, JsonMap payload, {String operation = 'upsert', int? baseVersion}) => db.execute('''INSERT OR REPLACE INTO outbox(id,table_name,entity_id,operation,payload_json,base_version,status,attempts,next_attempt_at,error,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)''', [
        newId(), table, entityId, operation, jsonEncode(payload), baseVersion, 'pending', 0, nowIso(), null, nowIso(),
      ]);

  Future<List<LocalOutbox>> pendingOutbox() async => (await db.select("SELECT * FROM outbox WHERE status = 'pending' AND next_attempt_at <= ? ORDER BY created_at ASC LIMIT 100", [nowIso()])).map(LocalOutbox.fromRow).toList();
  Future<List<LocalOutbox>> outbox({String? status}) async {
    final rows = status == null
        ? await db.select('SELECT * FROM outbox ORDER BY created_at DESC')
        : await db.select('SELECT * FROM outbox WHERE status = ? ORDER BY created_at DESC', [status]);
    return rows.map(LocalOutbox.fromRow).toList();
  }

  Future<void> markOutboxSent(String id) => db.execute("UPDATE outbox SET status = 'sent', error = NULL WHERE id = ?", [id]);

  Future<void> updateOutbox(String id, {required String status, required int attempts, required String nextAttemptAt, required String? error}) => db.execute('UPDATE outbox SET status = ?, attempts = ?, next_attempt_at = ?, error = ? WHERE id = ?', [status, attempts, nextAttemptAt, error, id]);

  Future<void> retryOutbox(String id) => db.execute("UPDATE outbox SET status = 'pending', next_attempt_at = ?, error = NULL WHERE id = ?", [nowIso(), id]);

  Future<int> pendingCount() async {
    final rows = await db.select("SELECT COUNT(*) AS count FROM outbox WHERE status IN ('pending','needs_review')");
    return asInt(rows.first['count']);
  }
}

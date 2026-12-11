import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/models.dart';
import '../../core/utils/time.dart';
import '../local/local_repository.dart';
import 'supabase_service.dart';

enum SyncStatus { synced, syncing, offline, needsReview }

class SyncSnapshot {
  const SyncSnapshot({
    required this.status,
    required this.pending,
    this.lastSyncAt,
    this.lastError,
    this.serverTime,
    this.clockSkewMinutes,
  });

  final SyncStatus status;
  final int pending;
  final String? lastSyncAt;
  final String? lastError;
  final String? serverTime;
  final int? clockSkewMinutes;
}

class SyncService {
  SyncService({required this.local, required this.supabase})
      : snapshot = ValueNotifier(const SyncSnapshot(status: SyncStatus.offline, pending: 0));

  final LocalRepository local;
  final SupabaseService? supabase;
  final ValueNotifier<SyncSnapshot> snapshot;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  RealtimeChannel? _realtime;
  Timer? _timer;
  bool _running = false;
  bool _started = false;

  bool get isConfigured => supabase != null;

  void start() {
    if (_started) return;
    _started = true;
    _connectivity = Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((result) => result != ConnectivityResult.none)) unawaited(syncNow());
    });
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(syncNow()));
    _subscribeRealtime();
    unawaited(syncNow());
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _connectivity?.cancel();
    _connectivity = null;
    if (_realtime != null && supabase != null) {
      supabase!.client.removeChannel(_realtime!);
    }
    _realtime = null;
    snapshot.dispose();
  }

  Future<void> syncNow() async {
    final pendingBefore = await local.pendingCount();
    final client = supabase?.client;
    if (client == null || client.auth.currentUser == null) {
      _publish(SyncSnapshot(status: SyncStatus.offline, pending: pendingBefore));
      return;
    }
    if (_running) return;
    _running = true;
    _publish(SyncSnapshot(status: SyncStatus.syncing, pending: pendingBefore));
    try {
      await _updateServerClock(client);
      var blocked = false;
      final pending = await local.pendingOutbox();
      for (final item in pending) {
        try {
          await _sendOne(client, item);
        } catch (error) {
          blocked = true;
          await _recordFailure(item, error);
          break; // FIFO: never let a later write pass a failed earlier write.
        }
      }
      if (!blocked) await _pullRemote(client);
      final remaining = await local.pendingOutbox();
      final needsReview = await local.outbox(status: 'needs_review');
      _publish(SyncSnapshot(
        status: needsReview.isNotEmpty ? SyncStatus.needsReview : remaining.isEmpty ? SyncStatus.synced : SyncStatus.offline,
        pending: remaining.length + needsReview.length,
        lastSyncAt: nowIso(),
        lastError: needsReview.isEmpty ? null : needsReview.first.error,
        serverTime: await local.db.metaValue('server-time'),
        clockSkewMinutes: asInt(await local.db.metaValue('clock-skew-minutes')),
      ));
    } catch (error) {
      _publish(SyncSnapshot(status: SyncStatus.offline, pending: await local.pendingCount(), lastError: '$error'));
    } finally {
      _running = false;
    }
  }

  void _publish(SyncSnapshot next) => snapshot.value = next;

  Future<void> _updateServerClock(SupabaseClient client) async {
    final result = await client.rpc<dynamic>('server_time');
    final server = result is DateTime ? result.toUtc() : DateTime.tryParse('$result')?.toUtc();
    if (server == null) return;
    final skew = DateTime.now().toUtc().difference(server).inMinutes;
    await local.db.setMeta('server-time', server.toIso8601String());
    await local.db.setMeta('clock-skew-minutes', '$skew');
  }

  Future<void> _recordFailure(LocalOutbox item, Object error) async {
    final attempts = item.attempts + 1;
    final postgrest = error is PostgrestException ? error : null;
    final retryable = error is! FormatException && error is! StateError &&
        (postgrest == null ||
        postgrest.code == '08006' ||
        postgrest.code == 'PGRST301' ||
        (postgrest.code ?? '').startsWith('5'));

    final needsReview = !retryable || attempts >= 4;
    final delaySeconds = attempts >= 6 ? 300 : 1 << attempts;
    final message = postgrest?.message ?? '$error';
    await local.updateOutbox(
      item.id,
      status: needsReview ? 'needs_review' : 'pending',
      attempts: attempts,
      nextAttemptAt: DateTime.now().toUtc().add(Duration(seconds: delaySeconds)).toIso8601String(),
      error: message,
    );
    if (item.table == 'ledger_entries') await local.markLedgerState(item.entityId, needsReview ? 'needs_review' : 'pending');
  }

  Future<void> _sendOne(SupabaseClient client, LocalOutbox item) async {
    final payload = Map<String, dynamic>.from(item.payload);
    switch (item.table) {
      case 'ledger_entries':
        await _insertIdempotent(client, item.table, item.entityId, payload);
        await local.markLedgerState(item.entityId, 'sent');
        break;
      case 'entry_comments':
        await _insertIdempotent(client, item.table, item.entityId, payload);
        break;
      case 'profiles':
        final id = payload.remove('id') as String?;
        if (id == null) throw const FormatException('missing profile id');
        await client.from('profiles').update(payload).eq('id', id);
        break;
      case 'notifications':
        final id = payload.remove('id') as String?;
        if (id == null) throw const FormatException('missing notification id');
        await client.from('notifications').update(payload).eq('id', id);
        break;
      case 'push_subscriptions':
        await client.from('push_subscriptions').upsert(payload, onConflict: 'endpoint');
        break;
      case 'goals':
        await _syncVersioned(client, item, payload, const ['name', 'icon', 'target_minor', 'deadline', 'archived']);
        break;
      case 'bill_templates':
        await _syncVersioned(client, item, payload, const ['name', 'icon', 'category_id', 'due_day', 'due_last_day', 'remind_days_before', 'estimated_amount_minor', 'default_payer_source', 'active', 'start_period']);
        break;
      case 'budgets':
        await _syncVersioned(client, item, payload, const ['category_id', 'monthly_limit_minor']);
        break;
      default:
        throw StateError('Unsupported outbox table: ${item.table}');
    }
    await local.markOutboxSent(item.id);
  }

  Future<void> _insertIdempotent(SupabaseClient client, String table, String id, JsonMap payload) async {
    final existing = await client.from(table).select('id').eq('id', id).maybeSingle();
    if (existing != null) return;
    await client.from(table).insert(payload);
  }

  Future<void> _syncVersioned(SupabaseClient client, LocalOutbox item, JsonMap payload, List<String> allowed) async {
    final id = payload['id'] as String?;
    if (id == null) throw const FormatException('missing versioned row id');
    final current = await client.from(item.table).select('id,version').eq('id', id).maybeSingle();
    final remoteVersion = current?['version'];
    if (current != null && item.baseVersion != null && asInt(remoteVersion) != item.baseVersion) {
      throw const FormatException('التعديل اتعارض مع نسخة أحدث على الموبايل التاني');
    }
    if (current == null) {
      await client.from(item.table).insert(payload);
    } else {
      final changes = <String, dynamic>{for (final field in allowed) if (payload.containsKey(field)) field: payload[field]};
      if (changes.isNotEmpty) await client.from(item.table).update(changes).eq('id', id);
    }
  }

  Future<void> _pullRemote(SupabaseClient client) async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return;
    final membershipRows = List<Map<String, dynamic>>.from(await client.from('memberships').select('*').eq('user_id', userId));
    final activeMembership = membershipRows.map(Membership.fromJson).where((item) => item.leftAt == null).firstOrNull;
    final householdId = activeMembership?.householdId;
    if (householdId == null) {
      await local.setContext(userId: userId);
      final globalCategories = List<Map<String, dynamic>>.from(await client.from('categories').select('*').isFilter('household_id', null));
      for (final row in globalCategories) await local.upsertCategory(Category.fromJson(row));
      return;
    }

    final allMembershipRows = List<Map<String, dynamic>>.from(await client.from('memberships').select('*').eq('household_id', householdId));
    final memberships = allMembershipRows.map(Membership.fromJson).where((item) => item.leftAt == null).toList();
    await local.replaceMemberships(householdId, memberships);
    final household = await client.from('households').select('*').eq('id', householdId).maybeSingle();
    if (household != null) await local.upsertHousehold(Household.fromJson(Map<String, dynamic>.from(household)));

    final categoryResponse = await client.from('categories').select('*').or('household_id.is.null,household_id.eq.$householdId');
    for (final row in List<Map<String, dynamic>>.from(categoryResponse)) await local.upsertCategory(Category.fromJson(row));

    final profileIds = <String>{userId, ...memberships.map((item) => item.userId)}.toList();
    final profileResponse = await client.from('profiles').select('*').inFilter('id', profileIds);
    for (final row in List<Map<String, dynamic>>.from(profileResponse)) await local.upsertProfile(Profile.fromJson(row));

    final notificationResponse = await client.from('notifications').select('*').eq('recipient_id', userId).order('created_at', ascending: false).limit(200);
    for (final row in List<Map<String, dynamic>>.from(notificationResponse)) await local.upsertNotification(NotificationItem.fromJson(row));

    final entryResponse = await client.from('ledger_entries').select('*').eq('household_id', householdId).order('occurred_at', ascending: false).limit(5000);
    for (final row in List<Map<String, dynamic>>.from(entryResponse)) await local.saveLedger(LedgerEntry.fromJson(row), enqueue: false);
    final templateResponse = await client.from('bill_templates').select('*').eq('household_id', householdId);
    for (final row in List<Map<String, dynamic>>.from(templateResponse)) await local.upsertTemplate(BillTemplate.fromJson(row));
    final billResponse = await client.from('bill_instances').select('*').eq('household_id', householdId);
    for (final row in List<Map<String, dynamic>>.from(billResponse)) await local.upsertBill(BillInstance.fromJson(row));
    final budgetResponse = await client.from('budgets').select('*').eq('household_id', householdId);
    for (final row in List<Map<String, dynamic>>.from(budgetResponse)) await local.upsertBudget(Budget.fromJson(row));
    final goalResponse = await client.from('goals').select('*').eq('household_id', householdId);
    for (final row in List<Map<String, dynamic>>.from(goalResponse)) await local.upsertGoal(Goal.fromJson(row));
    final commentResponse = await client.from('entry_comments').select('*').eq('household_id', householdId);
    for (final row in List<Map<String, dynamic>>.from(commentResponse)) await local.upsertComment(CommentItem.fromJson(row));
    await local.setContext(userId: userId, householdId: householdId);
  }

  void _subscribeRealtime() {
    final client = supabase?.client;
    if (client == null || _realtime != null) return;
    _realtime = client.channel('baytna-flutter-sync');
    for (final table in const ['ledger_entries', 'bill_instances', 'bill_templates', 'budgets', 'goals', 'notifications', 'memberships', 'households', 'profiles', 'entry_comments']) {
      _realtime!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => unawaited(syncNow()),
      );
    }
    _realtime!.subscribe();
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

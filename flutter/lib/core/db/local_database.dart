import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A deliberately small SQL wrapper over Drift's native executor.
///
/// The SQL column names mirror supabase/schema.sql. That keeps the offline
/// copy boring to inspect and makes pull/push payloads lossless.
class DriftLocalDatabase {
  DriftLocalDatabase._(this._executor);

  final QueryExecutor _executor;

  static Future<DriftLocalDatabase> open() async {
    DriftLocalDatabase? database;
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File(p.join(directory.path, 'baytna.sqlite'));
      database = DriftLocalDatabase._(NativeDatabase.createInBackground(file, logStatements: false));
      await database._migrate();
      return database;
    } catch (error) {
      // A first install can have a temporarily unavailable path provider or a
      // database left behind by an interrupted preview build. Keep the app
      // usable while the user is offline instead of failing before Flutter's
      // first frame. The normal file-backed database is still preferred and
      // used automatically on the next successful launch.
      debugPrint('File-backed database unavailable, using memory database: $error');
      try {
        await database?.close();
      } catch (_) {
        // The failed executor may already be closed.
      }
      final memoryDatabase = DriftLocalDatabase._(NativeDatabase.memory(logStatements: false));
      await memoryDatabase._migrate();
      return memoryDatabase;
    }
  }

  Future<List<Map<String, Object?>>> select(String sql, [List<Object?> args = const []]) => _executor.runSelect(sql, args);
  Future<void> execute(String sql, [List<Object?> args = const []]) => _executor.runCustom(sql, args);

  Future<T> transaction<T>(Future<T> Function() action) async {
    await execute('BEGIN IMMEDIATE');
    try {
      final value = await action();
      await execute('COMMIT');
      return value;
    } catch (_) {
      await execute('ROLLBACK');
      rethrow;
    }
  }

  Future<void> _migrate() async {
    await execute('PRAGMA foreign_keys = ON');
    await execute('PRAGMA journal_mode = WAL');
    final hasMeta = await select("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'meta'");
    if (hasMeta.isEmpty) {
      await _createSchema();
      await setMeta('schema-version', '2');
      return;
    }
    final version = await metaValue('schema-version');
    if (version != '2') {
      // Version 1 was never shipped. A defensive reset prevents a partially
      // written preview database from being interpreted as current data.
      await _dropSchema();
      await _createSchema();
      await setMeta('schema-version', '2');
    }
  }

  Future<void> _dropSchema() async {
    for (final table in const [
      'outbox', 'attachments', 'comments', 'entry_comments', 'notifications',
      'ledger_entries', 'bill_instances', 'bill_templates', 'goals', 'budgets',
      'categories', 'memberships', 'households', 'profiles', 'meta',
    ]) {
      await execute('DROP TABLE IF EXISTS $table');
    }
  }

  Future<void> _createSchema() async {
    await transaction(() async {
      await execute('''CREATE TABLE IF NOT EXISTS profiles(
        id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        avatar_key TEXT NOT NULL DEFAULT 'a1',
        locale TEXT NOT NULL DEFAULT 'ar',
        theme TEXT NOT NULL DEFAULT 'system',
        digits TEXT NOT NULL DEFAULT 'latin',
        hide_amounts_in_push INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS households(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        status TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'EGP',
        timezone TEXT NOT NULL DEFAULT 'Africa/Cairo',
        large_amount_minor INTEGER NOT NULL DEFAULT 500000,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL,
        closed_at TEXT
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS memberships(
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        household_id TEXT NOT NULL,
        color_slot INTEGER NOT NULL,
        joined_at TEXT NOT NULL,
        left_at TEXT
      )''');
      await execute('CREATE INDEX IF NOT EXISTS memberships_household ON memberships(household_id, left_at)');
      await execute('''CREATE TABLE IF NOT EXISTS categories(
        id TEXT PRIMARY KEY,
        household_id TEXT,
        key TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        icon TEXT NOT NULL,
        kind TEXT NOT NULL,
        sort_order INTEGER NOT NULL,
        is_archived INTEGER NOT NULL DEFAULT 0
      )''');
      await execute('CREATE INDEX IF NOT EXISTS categories_household ON categories(household_id, kind, is_archived)');
      await execute('''CREATE TABLE IF NOT EXISTS goals(
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        target_minor INTEGER NOT NULL,
        deadline TEXT,
        archived INTEGER NOT NULL DEFAULT 0,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS bill_templates(
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        category_id TEXT,
        due_day INTEGER,
        due_last_day INTEGER NOT NULL DEFAULT 0,
        remind_days_before INTEGER NOT NULL DEFAULT 3,
        estimated_amount_minor INTEGER,
        default_payer_source TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1,
        start_period TEXT NOT NULL,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS bill_instances(
        id TEXT PRIMARY KEY,
        template_id TEXT NOT NULL,
        household_id TEXT NOT NULL,
        period TEXT NOT NULL,
        due_date TEXT NOT NULL,
        status TEXT NOT NULL,
        entry_id TEXT,
        paid_by TEXT,
        paid_at TEXT,
        created_at TEXT NOT NULL,
        UNIQUE(template_id, period)
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS ledger_entries(
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        author_id TEXT NOT NULL,
        type TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        category_id TEXT,
        note TEXT,
        payer_source TEXT NOT NULL,
        is_exceptional INTEGER NOT NULL DEFAULT 0,
        is_important INTEGER NOT NULL DEFAULT 0,
        occurred_at TEXT NOT NULL,
        created_at_device TEXT NOT NULL,
        tz_offset_minutes INTEGER NOT NULL,
        server_received_at TEXT,
        clock_skew_flag INTEGER NOT NULL DEFAULT 0,
        duplicate_flag INTEGER NOT NULL DEFAULT 0,
        reverses_entry_id TEXT,
        bill_instance_id TEXT,
        goal_id TEXT,
        settled_user_id TEXT,
        splits TEXT,
        attachment_path TEXT,
        sync_state TEXT NOT NULL DEFAULT 'pending'
      )''');
      await execute('CREATE INDEX IF NOT EXISTS ledger_household_time ON ledger_entries(household_id, occurred_at DESC, id)');
      await execute('''CREATE TABLE IF NOT EXISTS entry_comments(
        id TEXT PRIMARY KEY,
        entry_id TEXT NOT NULL,
        household_id TEXT NOT NULL,
        author_id TEXT NOT NULL,
        body TEXT NOT NULL,
        created_at_device TEXT NOT NULL,
        server_received_at TEXT
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS budgets(
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        category_id TEXT,
        monthly_limit_minor INTEGER NOT NULL,
        updated_at TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS notifications(
        id TEXT PRIMARY KEY,
        household_id TEXT NOT NULL,
        recipient_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        entry_id TEXT,
        payload TEXT NOT NULL DEFAULT '{}',
        occurred_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        read_at TEXT
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS attachments(
        id TEXT PRIMARY KEY,
        entry_id TEXT NOT NULL,
        household_id TEXT NOT NULL,
        local_path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        remote_path TEXT,
        sync_state TEXT NOT NULL,
        created_at TEXT NOT NULL
      )''');
      await execute('''CREATE TABLE IF NOT EXISTS outbox(
        id TEXT PRIMARY KEY,
        table_name TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        base_version INTEGER,
        status TEXT NOT NULL DEFAULT 'pending',
        attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at TEXT NOT NULL,
        error TEXT,
        created_at TEXT NOT NULL
      )''');
      await execute('CREATE INDEX IF NOT EXISTS outbox_fifo ON outbox(status, next_attempt_at, created_at)');
      await execute('CREATE UNIQUE INDEX IF NOT EXISTS outbox_dedupe ON outbox(table_name, entity_id, operation, status) WHERE status = \'pending\'');
      await execute('''CREATE TABLE IF NOT EXISTS meta(
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )''');
    });
  }

  Future<String?> metaValue(String key) async {
    final rows = await select('SELECT value FROM meta WHERE key = ? LIMIT 1', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) => execute('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [key, value]);
  Future<void> deleteMeta(String key) => execute('DELETE FROM meta WHERE key = ?', [key]);
  Future<void> close() => _executor.close();
}

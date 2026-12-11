import 'dart:convert';

typedef JsonMap = Map<String, dynamic>;

int asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

bool asBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value.toLowerCase() == 'true' || value == '1';
  return fallback;
}

String? asString(Object? value) => value == null ? null : '$value';

JsonMap asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is String && value.isNotEmpty) {
    final decoded = jsonDecode(value);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  }
  return <String, dynamic>{};
}

List<Map<String, Object?>>? asParts(Object? value) {
  if (value == null) return null;
  Object? decoded = value;
  if (value is String && value.isNotEmpty) decoded = jsonDecode(value);
  if (decoded is! List) return null;
  return decoded.map((part) => Map<String, Object?>.from(part as Map)).toList();
}

class Profile {
  const Profile({
    required this.id,
    required this.displayName,
    required this.avatarKey,
    this.locale = 'ar',
    this.theme = 'system',
    this.digits = 'latin',
    this.hideAmountsInPush = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String displayName;
  final String avatarKey;
  final String locale;
  final String theme;
  final String digits;
  final bool hideAmountsInPush;
  final String createdAt;
  final String updatedAt;

  factory Profile.fromJson(JsonMap json) => Profile(
        id: '${json['id'] ?? ''}',
        displayName: '${json['display_name'] ?? 'صاحب البيت'}',
        avatarKey: '${json['avatar_key'] ?? 'a1'}',
        locale: '${json['locale'] ?? 'ar'}',
        theme: '${json['theme'] ?? 'system'}',
        digits: '${json['digits'] ?? 'latin'}',
        hideAmountsInPush: asBool(json['hide_amounts_in_push']),
        createdAt: '${json['created_at'] ?? ''}',
        updatedAt: '${json['updated_at'] ?? ''}',
      );

  JsonMap toJson() => {
        'id': id,
        'display_name': displayName,
        'avatar_key': avatarKey,
        'locale': locale,
        'theme': theme,
        'digits': digits,
        'hide_amounts_in_push': hideAmountsInPush,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

class Household {
  const Household({
    required this.id,
    required this.name,
    required this.status,
    this.currency = 'EGP',
    this.timezone = 'Africa/Cairo',
    this.largeAmountMinor = 500000,
    required this.createdBy,
    required this.createdAt,
    this.closedAt,
  });

  final String id;
  final String name;
  final String status;
  final String currency;
  final String timezone;
  final int largeAmountMinor;
  final String createdBy;
  final String createdAt;
  final String? closedAt;

  factory Household.fromJson(JsonMap json) => Household(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'بيتنا'}',
        status: '${json['status'] ?? 'pending'}',
        currency: '${json['currency'] ?? 'EGP'}',
        timezone: '${json['timezone'] ?? 'Africa/Cairo'}',
        largeAmountMinor: asInt(json['large_amount_minor'], 500000),
        createdBy: '${json['created_by'] ?? ''}',
        createdAt: '${json['created_at'] ?? ''}',
        closedAt: asString(json['closed_at']),
      );

  JsonMap toJson() => {
        'id': id,
        'name': name,
        'status': status,
        'currency': currency,
        'timezone': timezone,
        'large_amount_minor': largeAmountMinor,
        'created_by': createdBy,
        'created_at': createdAt,
        'closed_at': closedAt,
      };
}

class Membership {
  const Membership({
    required this.id,
    required this.userId,
    required this.householdId,
    required this.colorSlot,
    required this.joinedAt,
    this.leftAt,
  });

  final String id;
  final String userId;
  final String householdId;
  final int colorSlot;
  final String joinedAt;
  final String? leftAt;

  factory Membership.fromJson(JsonMap json) => Membership(
        id: '${json['id'] ?? ''}',
        userId: '${json['user_id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        colorSlot: asInt(json['color_slot'], 1),
        joinedAt: '${json['joined_at'] ?? ''}',
        leftAt: asString(json['left_at']),
      );

  JsonMap toJson() => {
        'id': id,
        'user_id': userId,
        'household_id': householdId,
        'color_slot': colorSlot,
        'joined_at': joinedAt,
        'left_at': leftAt,
      };
}

class Category {
  const Category({
    required this.id,
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.icon,
    required this.kind,
    required this.sortOrder,
    this.householdId,
    this.isArchived = false,
  });

  final String id;
  final String key;
  final String nameAr;
  final String? nameEn;
  final String icon;
  final String kind;
  final int sortOrder;
  final String? householdId;
  final bool isArchived;

  factory Category.fromJson(JsonMap json) => Category(
        id: '${json['id'] ?? ''}',
        key: '${json['key'] ?? ''}',
        nameAr: '${json['name_ar'] ?? json['name'] ?? 'تاني'}',
        nameEn: asString(json['name_en']),
        icon: '${json['icon'] ?? 'other'}',
        kind: '${json['kind'] ?? 'expense'}',
        sortOrder: asInt(json['sort_order']),
        householdId: asString(json['household_id']),
        isArchived: asBool(json['is_archived']),
      );

  JsonMap toJson() => {
        'id': id,
        'household_id': householdId,
        'key': key,
        'name_ar': nameAr,
        'name_en': nameEn,
        'icon': icon,
        'kind': kind,
        'sort_order': sortOrder,
        'is_archived': isArchived,
      };
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.householdId,
    required this.authorId,
    required this.type,
    required this.amountMinor,
    this.categoryId,
    this.note,
    this.payerSource = 'fund',
    this.isExceptional = false,
    this.isImportant = false,
    required this.occurredAt,
    required this.createdAtDevice,
    this.tzOffsetMinutes = 120,
    this.serverReceivedAt,
    this.clockSkewFlag = false,
    this.duplicateFlag = false,
    this.reversesEntryId,
    this.billInstanceId,
    this.goalId,
    this.settledUserId,
    this.splits,
    this.attachmentPath,
    this.syncState = 'pending',
  });

  final String id;
  final String householdId;
  final String authorId;
  final String type;
  final int amountMinor;
  final String? categoryId;
  final String? note;
  final String payerSource;
  final bool isExceptional;
  final bool isImportant;
  final String occurredAt;
  final String createdAtDevice;
  final int tzOffsetMinutes;
  final String? serverReceivedAt;
  final bool clockSkewFlag;
  final bool duplicateFlag;
  final String? reversesEntryId;
  final String? billInstanceId;
  final String? goalId;
  final String? settledUserId;
  final List<Map<String, Object?>>? splits;
  final String? attachmentPath;
  final String syncState;

  factory LedgerEntry.fromJson(JsonMap json, {String? localState}) => LedgerEntry(
        id: '${json['id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        authorId: '${json['author_id'] ?? ''}',
        type: '${json['type'] ?? 'expense'}',
        amountMinor: asInt(json['amount_minor']),
        categoryId: asString(json['category_id']),
        note: asString(json['note']),
        payerSource: '${json['payer_source'] ?? 'fund'}',
        isExceptional: asBool(json['is_exceptional']),
        isImportant: asBool(json['is_important']),
        occurredAt: '${json['occurred_at'] ?? ''}',
        createdAtDevice: '${json['created_at_device'] ?? ''}',
        tzOffsetMinutes: asInt(json['tz_offset_minutes'], 120),
        serverReceivedAt: asString(json['server_received_at']),
        clockSkewFlag: asBool(json['clock_skew_flag']),
        duplicateFlag: asBool(json['duplicate_flag']),
        reversesEntryId: asString(json['reverses_entry_id']),
        billInstanceId: asString(json['bill_instance_id']),
        goalId: asString(json['goal_id']),
        settledUserId: asString(json['settled_user_id']),
        splits: asParts(json['splits']),
        attachmentPath: asString(json['attachment_path']),
        syncState: localState ?? '${json['sync_state'] ?? 'sent'}',
      );

  JsonMap toJson({bool includeLocalState = false}) => {
        'id': id,
        'household_id': householdId,
        'author_id': authorId,
        'type': type,
        'amount_minor': amountMinor,
        'category_id': categoryId,
        'note': note,
        'payer_source': payerSource,
        'is_exceptional': isExceptional,
        'is_important': isImportant,
        'occurred_at': occurredAt,
        'created_at_device': createdAtDevice,
        'tz_offset_minutes': tzOffsetMinutes,
        if (serverReceivedAt != null) 'server_received_at': serverReceivedAt,
        'clock_skew_flag': clockSkewFlag,
        'duplicate_flag': duplicateFlag,
        'reverses_entry_id': reversesEntryId,
        'bill_instance_id': billInstanceId,
        'goal_id': goalId,
        'settled_user_id': settledUserId,
        'splits': splits,
        'attachment_path': attachmentPath,
        if (includeLocalState) 'sync_state': syncState,
      };
}

class BillTemplate {
  const BillTemplate({
    required this.id,
    required this.householdId,
    required this.name,
    required this.icon,
    this.categoryId,
    this.dueDay,
    this.dueLastDay = false,
    this.remindDaysBefore = 3,
    this.estimatedAmountMinor,
    this.defaultPayerSource = 'fund',
    this.active = true,
    required this.startPeriod,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.version = 1,
  });

  final String id;
  final String householdId;
  final String name;
  final String icon;
  final String? categoryId;
  final int? dueDay;
  final bool dueLastDay;
  final int remindDaysBefore;
  final int? estimatedAmountMinor;
  final String defaultPayerSource;
  final bool active;
  final String startPeriod;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
  final int version;

  factory BillTemplate.fromJson(JsonMap json) => BillTemplate(
        id: '${json['id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        name: '${json['name'] ?? 'فاتورة'}',
        icon: '${json['icon'] ?? 'bill'}',
        categoryId: asString(json['category_id']),
        dueDay: json['due_day'] == null ? null : asInt(json['due_day']),
        dueLastDay: asBool(json['due_last_day']),
        remindDaysBefore: asInt(json['remind_days_before'], 3),
        estimatedAmountMinor: json['estimated_amount_minor'] == null ? null : asInt(json['estimated_amount_minor']),
        defaultPayerSource: '${json['default_payer_source'] ?? 'fund'}',
        active: asBool(json['active'], true),
        startPeriod: '${json['start_period'] ?? ''}',
        createdBy: '${json['created_by'] ?? ''}',
        createdAt: '${json['created_at'] ?? ''}',
        updatedAt: '${json['updated_at'] ?? ''}',
        version: asInt(json['version'], 1),
      );

  JsonMap toJson() => {
        'id': id,
        'household_id': householdId,
        'name': name,
        'icon': icon,
        'category_id': categoryId,
        'due_day': dueDay,
        'due_last_day': dueLastDay,
        'remind_days_before': remindDaysBefore,
        'estimated_amount_minor': estimatedAmountMinor,
        'default_payer_source': defaultPayerSource,
        'active': active,
        'start_period': startPeriod,
        'created_by': createdBy,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'version': version,
      };
}

class BillInstance {
  const BillInstance({
    required this.id,
    required this.templateId,
    required this.householdId,
    required this.period,
    required this.dueDate,
    required this.status,
    this.entryId,
    this.paidBy,
    this.paidAt,
    required this.createdAt,
  });

  final String id;
  final String templateId;
  final String householdId;
  final String period;
  final String dueDate;
  final String status;
  final String? entryId;
  final String? paidBy;
  final String? paidAt;
  final String createdAt;

  factory BillInstance.fromJson(JsonMap json) => BillInstance(
        id: '${json['id'] ?? ''}',
        templateId: '${json['template_id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        period: '${json['period'] ?? ''}',
        dueDate: '${json['due_date'] ?? ''}',
        status: '${json['status'] ?? 'pending'}',
        entryId: asString(json['entry_id']),
        paidBy: asString(json['paid_by']),
        paidAt: asString(json['paid_at']),
        createdAt: '${json['created_at'] ?? ''}',
      );

  JsonMap toJson() => {
        'id': id,
        'template_id': templateId,
        'household_id': householdId,
        'period': period,
        'due_date': dueDate,
        'status': status,
        'entry_id': entryId,
        'paid_by': paidBy,
        'paid_at': paidAt,
        'created_at': createdAt,
      };
}

class Budget {
  const Budget({
    required this.id,
    required this.householdId,
    this.categoryId,
    required this.monthlyLimitMinor,
    required this.updatedAt,
    this.version = 1,
  });

  final String id;
  final String householdId;
  final String? categoryId;
  final int monthlyLimitMinor;
  final String updatedAt;
  final int version;

  factory Budget.fromJson(JsonMap json) => Budget(
        id: '${json['id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        categoryId: asString(json['category_id']),
        monthlyLimitMinor: asInt(json['monthly_limit_minor']),
        updatedAt: '${json['updated_at'] ?? ''}',
        version: asInt(json['version'], 1),
      );

  JsonMap toJson() => {
        'id': id,
        'household_id': householdId,
        'category_id': categoryId,
        'monthly_limit_minor': monthlyLimitMinor,
        'updated_at': updatedAt,
        'version': version,
      };
}

class Goal {
  const Goal({
    required this.id,
    required this.householdId,
    required this.name,
    required this.icon,
    required this.targetMinor,
    this.deadline,
    this.archived = false,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.version = 1,
  });

  final String id;
  final String householdId;
  final String name;
  final String icon;
  final int targetMinor;
  final String? deadline;
  final bool archived;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
  final int version;

  factory Goal.fromJson(JsonMap json) => Goal(
        id: '${json['id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        name: '${json['name'] ?? 'هدف'}',
        icon: '${json['icon'] ?? 'goal'}',
        targetMinor: asInt(json['target_minor']),
        deadline: asString(json['deadline']),
        archived: asBool(json['archived']),
        createdBy: '${json['created_by'] ?? ''}',
        createdAt: '${json['created_at'] ?? ''}',
        updatedAt: '${json['updated_at'] ?? ''}',
        version: asInt(json['version'], 1),
      );

  JsonMap toJson() => {
        'id': id,
        'household_id': householdId,
        'name': name,
        'icon': icon,
        'target_minor': targetMinor,
        'deadline': deadline,
        'archived': archived,
        'created_by': createdBy,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'version': version,
      };
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.householdId,
    required this.recipientId,
    required this.kind,
    this.entryId,
    required this.payload,
    required this.occurredAt,
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final String householdId;
  final String recipientId;
  final String kind;
  final String? entryId;
  final JsonMap payload;
  final String occurredAt;
  final String createdAt;
  final String? readAt;

  factory NotificationItem.fromJson(JsonMap json) => NotificationItem(
        id: '${json['id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        recipientId: '${json['recipient_id'] ?? ''}',
        kind: '${json['kind'] ?? 'notice'}',
        entryId: asString(json['entry_id']),
        payload: asMap(json['payload'] ?? json['payload_json']),
        occurredAt: '${json['occurred_at'] ?? ''}',
        createdAt: '${json['created_at'] ?? ''}',
        readAt: asString(json['read_at']),
      );

  JsonMap toJson() => {
        'id': id,
        'household_id': householdId,
        'recipient_id': recipientId,
        'kind': kind,
        'entry_id': entryId,
        'payload': payload,
        'occurred_at': occurredAt,
        'created_at': createdAt,
        'read_at': readAt,
      };
}

class CommentItem {
  const CommentItem({
    required this.id,
    required this.entryId,
    required this.householdId,
    required this.authorId,
    required this.body,
    required this.createdAtDevice,
    this.serverReceivedAt,
  });

  final String id;
  final String entryId;
  final String householdId;
  final String authorId;
  final String body;
  final String createdAtDevice;
  final String? serverReceivedAt;

  factory CommentItem.fromJson(JsonMap json) => CommentItem(
        id: '${json['id'] ?? ''}',
        entryId: '${json['entry_id'] ?? ''}',
        householdId: '${json['household_id'] ?? ''}',
        authorId: '${json['author_id'] ?? ''}',
        body: '${json['body'] ?? ''}',
        createdAtDevice: '${json['created_at_device'] ?? ''}',
        serverReceivedAt: asString(json['server_received_at']),
      );

  JsonMap toJson() => {
        'id': id,
        'entry_id': entryId,
        'household_id': householdId,
        'author_id': authorId,
        'body': body,
        'created_at_device': createdAtDevice,
        if (serverReceivedAt != null) 'server_received_at': serverReceivedAt,
      };
}

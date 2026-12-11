import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/models/models.dart';
import '../utils/time.dart';

class LocalNotificationsService {
  LocalNotificationsService(this._plugin);
  final FlutterLocalNotificationsPlugin _plugin;

  static Future<LocalNotificationsService> initialize() async {
    final plugin = FlutterLocalNotificationsPlugin();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await plugin.initialize(settings);
    return LocalNotificationsService(plugin);
  }

  Future<void> requestPermission() async {
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  }

  Future<void> showSyncNotice({required String title, required String body}) => _plugin.show(
        DateTime.now().millisecondsSinceEpoch.remainder(2147483647),
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'baytna_updates',
            'تحديثات بيتنا',
            channelDescription: 'تنبيهات حركة البيت والمزامنة',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
      );

  Future<void> scheduleBills(List<BillInstance> bills, List<BillTemplate> templates) async {
    for (final bill in bills.where((item) => item.status == 'pending')) {
      final template = templates.where((item) => item.id == bill.templateId).firstOrNull;
      if (template == null) continue;
      final due = DateTime.tryParse(bill.dueDate);
      if (due == null) continue;
      final scheduledDate = due.subtract(Duration(days: template.remindDaysBefore));
      final scheduled = tz.TZDateTime(cairoLocation, scheduledDate.year, scheduledDate.month, scheduledDate.day, 9);
      if (scheduled.isBefore(tz.TZDateTime.now(cairoLocation))) continue;
      await _plugin.zonedSchedule(
        _notificationId(bill.id),
        template.name,
        template.estimatedAmountMinor == null ? 'الفاتورة قربت تستحق' : 'متوقع ${template.estimatedAmountMinor! ~/ 100} جنيه',
        scheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'baytna_bills',
            'الفواتير والتذكيرات',
            channelDescription: 'تنبيهات الفواتير حتى من غير فتح التطبيق',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: bill.id,
      );
    }
  }

  Future<void> cancelAll() => _plugin.cancelAll();

  int _notificationId(String id) {
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

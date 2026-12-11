import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

const cairoLocationName = 'Africa/Cairo';

tz.Location get cairoLocation {
  try {
    return tz.getLocation(cairoLocationName);
  } catch (_) {
    return tz.local;
  }
}

String nowIso() => DateTime.now().toUtc().toIso8601String();
String currentMonth() => DateFormat('yyyy-MM').format(tz.TZDateTime.now(cairoLocation));
String cairoDateInput() => DateFormat('yyyy-MM-dd').format(tz.TZDateTime.now(cairoLocation));
String monthLabel(String month) => DateFormat('MMMM yyyy', 'ar_EG').format(DateTime.parse('$month-01'));

String occurredAtForDate(String date) => tz.TZDateTime(cairoLocation, int.parse(date.substring(0, 4)), int.parse(date.substring(5, 7)), int.parse(date.substring(8, 10)), 23, 59, 59).toUtc().toIso8601String();

DateTime parseDate(String value) => DateTime.tryParse(value)?.toLocal() ?? DateTime.now();

int cairoOffsetMinutes() => tz.TZDateTime.now(cairoLocation).timeZoneOffset.inMinutes;

import 'package:intl/intl.dart';

import 'arabic.dart';

/// All money in the application is integer piastres. 1250 means 12.50 EGP.
/// No double is used for parsing, calculations, or transport.
int parseMinor(String value) {
  var normalized = normalizeArabicDigits(value)
      .trim()
      .replaceAll(RegExp(r'جنيه|ج|\s'), '')
      .replaceAll(',', '');
  if (normalized.isEmpty || normalized.startsWith('-')) return 0;
  final match = RegExp(r'^(\d+)(?:\.(\d{0,2}))?$').firstMatch(normalized);
  if (match == null) return 0;
  final whole = int.tryParse(match.group(1)!);
  if (whole == null) return 0;
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  final piastres = fraction.isEmpty ? 0 : int.parse(fraction);
  final amount = whole * 100 + piastres;
  return amount > 0 ? amount : 0;
}

String formatMinor(int minor, {bool arabicDigits = false, bool currency = false}) {
  final sign = minor < 0 ? '−' : '';
  final absolute = minor.abs();
  final pounds = absolute ~/ 100;
  final piastres = absolute % 100;
  final grouped = NumberFormat('#,##0', 'en_US').format(pounds);
  final text = piastres == 0 ? '$sign$grouped' : '$sign$grouped.${piastres.toString().padLeft(2, '0')}';
  final localized = arabicDigits ? localizeArabicDigits(text) : text;
  return currency ? '$localized جنيه' : localized;
}

int sumMinor(Iterable<int> values) => values.fold(0, (sum, value) => sum + value);

bool isMinor(Object? value) => value is int;

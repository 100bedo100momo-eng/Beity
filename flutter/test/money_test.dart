import 'package:flutter_test/flutter_test.dart';

import 'package:baytna/core/utils/money.dart';

void main() {
  group('piastre money', () {
    test('parses decimal text without floating point', () {
      expect(parseMinor('12'), 1200);
      expect(parseMinor('12.5'), 1250);
      expect(parseMinor('12.50'), 1250);
      expect(parseMinor('١٢٫٥'), 1250);
      expect(parseMinor('1,250.75'), 125075);
    });

    test('rejects malformed and zero values', () {
      expect(parseMinor(''), 0);
      expect(parseMinor('0'), 0);
      expect(parseMinor('12.345'), 0);
      expect(parseMinor('-4'), 0);
      expect(parseMinor('12 جنيه'), 1200);
    });

    test('formats negative and localized values', () {
      expect(formatMinor(1250), '12.50');
      expect(formatMinor(-1250), '−12.50');
      expect(formatMinor(1250, arabicDigits: true), '١٢.٥٠');
      expect(formatMinor(1250, currency: true), '12.50 جنيه');
    });
  });
}

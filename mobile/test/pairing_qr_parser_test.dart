import 'package:flutter_test/flutter_test.dart';
import 'package:guardianx/core/utils/pairing_qr_parser.dart';

void main() {
  group('PairingQrParser', () {
    test('extracts plain 6-character alphanumeric pairing code', () {
      expect(PairingQrParser.extractPairingCode('GX89A2'), equals('GX89A2'));
      expect(PairingQrParser.extractPairingCode('  ab12cd  '), equals('AB12CD'));
    });

    test('extracts pairing code from deep-link URI query parameter', () {
      expect(
        PairingQrParser.extractPairingCode('guardianx://pair?code=9f4k2z'),
        equals('9F4K2Z'),
      );
      expect(
        PairingQrParser.extractPairingCode('https://guardianx.app/pair?code=XYZ123'),
        equals('XYZ123'),
      );
    });

    test('extracts pairing code from JSON QR payload', () {
      expect(
        PairingQrParser.extractPairingCode('{"code":"q1w2e3"}'),
        equals('Q1W2E3'),
      );
    });

    test('returns null for invalid or non-pairing QR strings', () {
      expect(PairingQrParser.extractPairingCode(null), isNull);
      expect(PairingQrParser.extractPairingCode(''), isNull);
      expect(PairingQrParser.extractPairingCode('SHORT'), isNull);
      expect(PairingQrParser.extractPairingCode('TOOLONG123'), isNull);
      expect(PairingQrParser.extractPairingCode('https://example.com'), isNull);
      expect(PairingQrParser.extractPairingCode('AB-12!'), isNull);
    });
  });
}

import 'dart:convert';

/// Extracts and validates a 6-character alphanumeric GuardianX pairing code
/// from raw QR code payloads (plain code, deep-link URI, or JSON object).
class PairingQrParser {
  static final RegExp _validCodeRegex = RegExp(r'^[A-Z0-9]{6}$');

  static String? extractPairingCode(String? rawValue) {
    if (rawValue == null) return null;
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) return null;

    // 1. Direct 6-character alphanumeric code (standard GuardianX Web & Mobile QR format)
    final upper = trimmed.toUpperCase();
    if (_validCodeRegex.hasMatch(upper)) {
      return upper;
    }

    // 2. JSON payload format e.g. {"code":"GX89A2"}
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map && decoded['code'] != null) {
          final candidate = decoded['code'].toString().trim().toUpperCase();
          if (_validCodeRegex.hasMatch(candidate)) {
            return candidate;
          }
        }
      } catch (_) {}
    }

    // 3. URI / deep-link format e.g. guardianx://pair?code=GX89A2
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final queryCode = uri.queryParameters['code']?.trim().toUpperCase();
      if (queryCode != null && _validCodeRegex.hasMatch(queryCode)) {
        return queryCode;
      }
    }

    return null;
  }
}

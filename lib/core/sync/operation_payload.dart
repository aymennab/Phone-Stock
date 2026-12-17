import 'dart:convert';

String encodeSyncPayload(Map<String, Object?> payload) => jsonEncode(payload);

Map<String, Object?> decodeSyncPayload(String payload) {
  final decoded = jsonDecode(payload);
  if (decoded is! Map) {
    throw const FormatException('Invalid synchronization payload');
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

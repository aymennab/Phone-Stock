import '../../../core/database/app_database.dart';

class QrService {
  QrService(this._db);
  final AppDatabase _db;

  String encodeDevice(String internalCode) =>
      'phonestock://device/$internalCode';

  String? decodeDevice(String payload) {
    final value = payload.trim();
    if (value.startsWith('phonestock://device/')) {
      final code = value.substring('phonestock://device/'.length).trim();
      return code.isEmpty ? null : code;
    }
    if (value.startsWith('PH-')) return value;
    return null;
  }

  Future<Device?> findByInternalCode(String internalCode, {String? storeId}) {
    final query = _db.select(_db.devices)
      ..where((d) => d.internalCode.equals(internalCode));
    if (storeId != null) {
      query.where((d) => d.storeId.equals(storeId));
    }
    return query.getSingleOrNull();
  }
}

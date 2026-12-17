class SaleRecord {
  const SaleRecord({
    required this.id,
    required this.deviceId,
    this.actualSellingPriceCentimes,
    required this.soldAt,
    required this.soldBy,
    this.notes,
    required this.version,
    this.syncStatus = 'local',
  });
  final String id;
  final String deviceId;
  final int? actualSellingPriceCentimes;
  final DateTime soldAt;
  final String soldBy;
  final String? notes;
  final int version;
  final String syncStatus;
}

class ReservationRecord {
  const ReservationRecord({
    required this.id,
    required this.deviceId,
    this.customerName,
    required this.reservedAt,
    this.expiresAt,
    this.notes,
    required this.status,
    required this.createdBy,
  });

  final String id;
  final String deviceId;
  final String? customerName;
  final DateTime reservedAt;
  final DateTime? expiresAt;
  final String? notes;
  final String status;
  final String createdBy;
}

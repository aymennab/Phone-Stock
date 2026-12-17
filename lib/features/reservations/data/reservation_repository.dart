import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/reservation_record.dart';

class ReservationRepository {
  ReservationRepository(this._db);
  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<ReservationRecord> createReservation({
    required String deviceId,
    required String userId,
    String? customerName,
    DateTime? expiresAt,
    String? notes,
  }) async {
    final device = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(deviceId))).getSingleOrNull();
    if (device == null) throw StateError('Device not found');
    if (device.status == 'sold')
      throw StateError('Cannot reserve a sold device');
    if (expiresAt != null && expiresAt.isBefore(DateTime.now()))
      throw ArgumentError('Expiration date must be in the future');

    final active =
        await (_db.select(_db.reservations)..where(
              (r) => r.deviceId.equals(deviceId) & r.status.equals('active'),
            ))
            .get();
    if (active.isNotEmpty)
      throw StateError('Device already has an active reservation');

    final now = DateTime.now();
    final id = _uuid.v4();
    await _db.transaction(() async {
      await _db
          .into(_db.reservations)
          .insert(
            ReservationsCompanion.insert(
              id: id,
              deviceId: deviceId,
              customerName: Value(customerName?.trim()),
              reservedAt: Value(now),
              expiresAt: Value(expiresAt),
              notes: Value(notes?.trim()),
              status: const Value('active'),
              createdBy: userId,
            ),
          );
      await (_db.update(
        _db.devices,
      )..where((d) => d.id.equals(deviceId))).write(
        DevicesCompanion(
          status: const Value('reserved'),
          version: Value(device.version + 1),
          updatedAt: Value(now),
        ),
      );
      await _addActivity(device.storeId, userId, deviceId, 'device_reserved', {
        'reservation_id': id,
      });
      await _enqueue('reserve', deviceId, {
        'base_version': device.serverVersion,
        'reservation_id': id,
        'customer_name': customerName?.trim(),
        'expires_at': expiresAt?.toIso8601String(),
        'notes': notes?.trim(),
        'status': 'active',
      });
    });

    return (await getReservation(id))!;
  }

  Future<ReservationRecord> updateReservation({
    required String reservationId,
    required String userId,
    String? customerName,
    DateTime? expiresAt,
    String? notes,
  }) async {
    final reservation = await (_db.select(
      _db.reservations,
    )..where((r) => r.id.equals(reservationId))).getSingleOrNull();
    if (reservation == null) throw StateError('Reservation not found');
    if (reservation.status != 'active')
      throw StateError('Only active reservations can be edited');

    await (_db.update(
      _db.reservations,
    )..where((r) => r.id.equals(reservationId))).write(
      ReservationsCompanion(
        customerName: Value(customerName?.trim()),
        expiresAt: Value(expiresAt),
        notes: Value(notes?.trim()),
      ),
    );

    final device = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(reservation.deviceId))).getSingleOrNull();
    if (device != null)
      await _addActivity(
        device.storeId,
        userId,
        reservation.deviceId,
        'reservation_updated',
        {'reservation_id': reservationId},
      );
    await _enqueue('update', reservation.deviceId, {
      'base_version': device?.serverVersion ?? 0,
      'reservation_id': reservationId,
      'changes': {
        'customer_name': customerName?.trim(),
        'expires_at': expiresAt?.toIso8601String(),
        'notes': notes?.trim(),
      },
    });
    return (await getReservation(reservationId))!;
  }

  Future<void> cancelReservation({
    required String reservationId,
    required String userId,
  }) async {
    await _db.transaction(() async {
      final reservation = await (_db.select(
        _db.reservations,
      )..where((r) => r.id.equals(reservationId))).getSingleOrNull();
      if (reservation == null) throw StateError('Reservation not found');
      if (reservation.status != 'active')
        throw StateError('Reservation is already closed');

      await (_db.update(_db.reservations)
            ..where((r) => r.id.equals(reservationId)))
          .write(const ReservationsCompanion(status: Value('cancelled')));
      final device = await (_db.select(
        _db.devices,
      )..where((d) => d.id.equals(reservation.deviceId))).getSingleOrNull();
      if (device != null && device.status == 'reserved') {
        await (_db.update(
          _db.devices,
        )..where((d) => d.id.equals(reservation.deviceId))).write(
          DevicesCompanion(
            status: const Value('available'),
            version: Value(device.version + 1),
            updatedAt: Value(DateTime.now()),
          ),
        );
        await _addActivity(
          device.storeId,
          userId,
          reservation.deviceId,
          'reservation_cancelled',
          {'reservation_id': reservationId},
        );
      }
      await _enqueue('cancelReservation', reservation.deviceId, {
        'base_version': device?.serverVersion ?? 0,
        'reservation_id': reservationId,
        'status': 'cancelled',
      });
    });
  }

  Future<List<ReservationRecord>> listForDevice(String deviceId) async {
    final rows =
        await (_db.select(_db.reservations)
              ..where((r) => r.deviceId.equals(deviceId))
              ..orderBy([(r) => OrderingTerm.desc(r.reservedAt)]))
            .get();
    return rows.map(_map).toList();
  }

  Future<ReservationRecord?> getReservation(String id) async {
    final row = await (_db.select(
      _db.reservations,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    return row == null ? null : _map(row);
  }

  ReservationRecord _map(Reservation row) => ReservationRecord(
    id: row.id,
    deviceId: row.deviceId,
    customerName: row.customerName,
    reservedAt: row.reservedAt,
    expiresAt: row.expiresAt,
    notes: row.notes,
    status: row.status,
    createdBy: row.createdBy,
  );

  Future<void> _addActivity(
    String storeId,
    String userId,
    String deviceId,
    String eventType,
    Map<String, Object?> metadata,
  ) async {
    await _db
        .into(_db.activityLogs)
        .insert(
          ActivityLogsCompanion.insert(
            id: _uuid.v4(),
            storeId: storeId,
            userId: userId,
            entityType: 'device',
            entityId: deviceId,
            eventType: eventType,
            metadata: Value(jsonEncode(metadata)),
            createdAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> _enqueue(
    String operationType,
    String deviceId,
    Map<String, Object?> payload,
  ) async {
    await _db
        .into(_db.syncOperations)
        .insert(
          SyncOperationsCompanion.insert(
            id: _uuid.v4(),
            entityType: 'reservation',
            entityId: deviceId,
            operationType: operationType,
            payload: jsonEncode(payload),
            status: const Value('pending'),
            retryCount: const Value(0),
            createdAt: Value(DateTime.now()),
          ),
        );
  }
}

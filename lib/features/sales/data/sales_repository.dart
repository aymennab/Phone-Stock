import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/sale_record.dart';

class SalesRepository {
  SalesRepository(this._db);
  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<SaleRecord> sellDevice({
    required String deviceId,
    required String userId,
    int? actualSellingPriceCentimes,
    String? notes,
  }) async {
    return _db.transaction(() async {
      final device = await (_db.select(
        _db.devices,
      )..where((d) => d.id.equals(deviceId))).getSingleOrNull();
      if (device == null) throw StateError('Device not found');
      if (device.deletedAt != null)
        throw StateError('Archived device cannot be sold');

      final existing = await (_db.select(
        _db.sales,
      )..where((s) => s.deviceId.equals(deviceId))).getSingleOrNull();
      if (existing != null || device.status == 'sold')
        throw StateError('Device has already been sold');

      final now = DateTime.now();
      final id = _uuid.v4();
      await _db
          .into(_db.sales)
          .insert(
            SalesCompanion.insert(
              id: id,
              deviceId: deviceId,
              actualSellingPriceCentimes: Value(actualSellingPriceCentimes),
              soldAt: Value(now),
              soldBy: userId,
              notes: Value(notes?.trim()),
              version: const Value(1),
            ),
          );
      await (_db.update(
        _db.devices,
      )..where((d) => d.id.equals(deviceId))).write(
        DevicesCompanion(
          status: const Value('sold'),
          version: Value(device.version + 1),
          updatedAt: Value(now),
        ),
      );

      final activeReservations =
          await (_db.select(_db.reservations)..where(
                (r) => r.deviceId.equals(deviceId) & r.status.equals('active'),
              ))
              .get();
      for (final reservation in activeReservations) {
        await (_db.update(_db.reservations)
              ..where((r) => r.id.equals(reservation.id)))
            .write(const ReservationsCompanion(status: Value('completed')));
      }

      await _db
          .into(_db.activityLogs)
          .insert(
            ActivityLogsCompanion.insert(
              id: _uuid.v4(),
              storeId: device.storeId,
              userId: userId,
              entityType: 'device',
              entityId: deviceId,
              eventType: 'device_sold',
              metadata: Value(
                jsonEncode({
                  'sale_id': id,
                  'actual_selling_price_centimes': actualSellingPriceCentimes,
                }),
              ),
              createdAt: Value(now),
            ),
          );
      await _db
          .into(_db.syncOperations)
          .insert(
            SyncOperationsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'sale',
              entityId: deviceId,
              operationType: 'sell',
              payload: jsonEncode({
                'base_version': device.serverVersion,
                'sale_id': id,
                'device_id': deviceId,
                'actual_selling_price_centimes': actualSellingPriceCentimes,
                'sold_at': now.toIso8601String(),
                'notes': notes?.trim(),
              }),
              status: const Value('pending'),
              retryCount: const Value(0),
              createdAt: Value(now),
            ),
          );

      return SaleRecord(
        id: id,
        deviceId: deviceId,
        actualSellingPriceCentimes: actualSellingPriceCentimes,
        soldAt: now,
        soldBy: userId,
        notes: notes?.trim(),
        version: 1,
      );
    });
  }

  Future<SaleRecord> correctSale({
    required String saleId,
    required String userId,
    int? actualSellingPriceCentimes,
    String? notes,
  }) async {
    final sale = await (_db.select(
      _db.sales,
    )..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (sale == null) throw StateError('Sale not found');
    final device = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(sale.deviceId))).getSingleOrNull();

    await _db.transaction(() async {
      await (_db.update(_db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(
          actualSellingPriceCentimes: Value(actualSellingPriceCentimes),
          notes: Value(notes?.trim()),
          version: Value(sale.version + 1),
        ),
      );
      if (device != null) {
        await _db
            .into(_db.activityLogs)
            .insert(
              ActivityLogsCompanion.insert(
                id: _uuid.v4(),
                storeId: device.storeId,
                userId: userId,
                entityType: 'sale',
                entityId: saleId,
                eventType: 'sale_corrected',
                metadata: Value(
                  jsonEncode({
                    'actual_selling_price_centimes': actualSellingPriceCentimes,
                  }),
                ),
                createdAt: Value(DateTime.now()),
              ),
            );
        await _db
            .into(_db.syncOperations)
            .insert(
              SyncOperationsCompanion.insert(
                id: _uuid.v4(),
                entityType: 'sale',
                entityId: sale.deviceId,
                operationType: 'correctSale',
                payload: jsonEncode({
                  'base_version': sale.version,
                  'sale_id': saleId,
                  'actual_selling_price_centimes': actualSellingPriceCentimes,
                  'notes': notes?.trim(),
                }),
                status: const Value('pending'),
                retryCount: const Value(0),
                createdAt: Value(DateTime.now()),
              ),
            );
      }
    });

    final updated = await (_db.select(
      _db.sales,
    )..where((s) => s.id.equals(saleId))).getSingle();
    return SaleRecord(
      id: updated.id,
      deviceId: updated.deviceId,
      actualSellingPriceCentimes: updated.actualSellingPriceCentimes,
      soldAt: updated.soldAt,
      soldBy: updated.soldBy,
      notes: updated.notes,
      version: updated.version,
    );
  }

  Future<List<SaleRecord>> listSales({DateTime? from, DateTime? to}) async {
    var query = _db.select(_db.sales);
    if (from != null || to != null) {
      query.where((s) {
        if (from != null && to != null)
          return s.soldAt.isBetweenValues(from, to);
        if (from != null) return s.soldAt.isBiggerOrEqualValue(from);
        return s.soldAt.isSmallerOrEqualValue(to!);
      });
    }
    final rows = await (query..orderBy([(s) => OrderingTerm.desc(s.soldAt)]))
        .get();
    final statuses = await _saleStatuses();
    return rows
        .map(
          (row) => SaleRecord(
            id: row.id,
            deviceId: row.deviceId,
            actualSellingPriceCentimes: row.actualSellingPriceCentimes,
            soldAt: row.soldAt,
            soldBy: row.soldBy,
            notes: row.notes,
            version: row.version,
            syncStatus: statuses[row.id] ?? 'local',
          ),
        )
        .toList();
  }

  Future<SaleRecord?> getSaleForDevice(String deviceId) async {
    final row = await (_db.select(
      _db.sales,
    )..where((s) => s.deviceId.equals(deviceId))).getSingleOrNull();
    return row == null
        ? null
        : SaleRecord(
            id: row.id,
            deviceId: row.deviceId,
            actualSellingPriceCentimes: row.actualSellingPriceCentimes,
            soldAt: row.soldAt,
            soldBy: row.soldBy,
            notes: row.notes,
            version: row.version,
            syncStatus: (await _saleStatuses())[row.id] ?? 'local',
          );
  }

  Future<Map<String, String>> _saleStatuses() async {
    final operations = await (_db.select(
      _db.syncOperations,
    )..where((operation) => operation.entityType.equals('sale'))).get();
    final result = <String, String>{};
    for (final operation in operations) {
      try {
        final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
        final saleId = payload['sale_id']?.toString();
        if (saleId == null) continue;
        result[saleId] = switch (operation.status) {
          'synced' => 'confirmed',
          'conflict' => 'conflict',
          'pending' || 'uploading' || 'failed' => 'pending',
          _ => 'local',
        };
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return result;
  }
}

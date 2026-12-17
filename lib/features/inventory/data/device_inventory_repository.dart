import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/device_inventory_models.dart';

class DeviceInventoryRepository {
  DeviceInventoryRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> _nextInternalCode(String storeId) async {
    final rows = await (_db.select(
      _db.devices,
    )..where((d) => d.storeId.equals(storeId))).get();
    final usedNumbers = rows
        .map((row) => int.tryParse(row.internalCode.replaceFirst('PH-', '')))
        .whereType<int>()
        .toSet();
    var number = rows.length + 1;
    while (usedNumbers.contains(number)) {
      number++;
    }
    return 'PH-${number.toString().padLeft(4, '0')}';
  }

  Future<DeviceRecord> createDevice({
    required String storeId,
    required String createdBy,
    required String brand,
    required String model,
    required String storage,
    String? ram,
    String? color,
    required String category,
    String? imei,
    String? serialNumber,
    String? purchaseDate,
    required int purchasePriceCentimes,
    required int additionalExpensesCentimes,
    required int minSellingPriceCentimes,
    required int maxSellingPriceCentimes,
    int? batteryHealth,
    String? conditionNotes,
    required List<DeviceInspection> inspections,
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    final internalCode = await _nextInternalCode(storeId);

    await _db.transaction(() async {
      await _db
          .into(_db.devices)
          .insert(
            DevicesCompanion.insert(
              id: id,
              storeId: storeId,
              internalCode: internalCode,
              brand: brand.trim(),
              model: model.trim(),
              storage: storage.trim(),
              ram: Value(ram?.trim()),
              color: Value(color?.trim()),
              category: category,
              imei: Value(imei?.trim()),
              serialNumber: Value(serialNumber?.trim()),
              purchaseDate: Value(purchaseDate),
              purchasePriceCentimes: Value(purchasePriceCentimes),
              additionalExpensesCentimes: Value(additionalExpensesCentimes),
              minSellingPriceCentimes: Value(minSellingPriceCentimes),
              maxSellingPriceCentimes: Value(maxSellingPriceCentimes),
              batteryHealth: Value(batteryHealth),
              conditionNotes: Value(conditionNotes?.trim()),
              status: const Value('available'),
              version: const Value(1),
              createdBy: createdBy,
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      for (final inspection in inspections) {
        await _db
            .into(_db.deviceChecks)
            .insert(
              DeviceChecksCompanion.insert(
                id: _uuid.v4(),
                deviceId: id,
                component: inspection.component,
                condition: inspection.condition,
                verificationSource: inspection.verificationSource,
                notes: Value(inspection.notes),
                updatedAt: Value(now),
              ),
            );
      }

      await _addActivity(
        storeId: storeId,
        userId: createdBy,
        entityId: id,
        eventType: 'device_created',
        metadata: {'internal_code': internalCode},
      );
      await _enqueueCreateOrUpdate(
        entityId: id,
        operationType: 'create',
        payload: {
          'base_version': 0,
          'internal_code': internalCode,
          'data': {
            'brand': brand.trim(),
            'model': model.trim(),
            'storage': storage.trim(),
            'ram': ram?.trim(),
            'color': color?.trim(),
            'category': category,
            'imei': imei?.trim(),
            'serial_number': serialNumber?.trim(),
            'purchase_date': purchaseDate,
            'purchase_price_centimes': purchasePriceCentimes,
            'additional_expenses_centimes': additionalExpensesCentimes,
            'min_selling_price_centimes': minSellingPriceCentimes,
            'max_selling_price_centimes': maxSellingPriceCentimes,
            'battery_health': batteryHealth,
            'condition_notes': conditionNotes?.trim(),
            'inspections': inspections
                .map(
                  (inspection) => {
                    'component': inspection.component,
                    'condition': inspection.condition,
                    'verification_source': inspection.verificationSource,
                    'notes': inspection.notes,
                  },
                )
                .toList(),
          },
        },
      );
    });

    return (await getDevice(id))!;
  }

  Future<DeviceRecord> updateDevice({
    required String id,
    required String userId,
    required String brand,
    required String model,
    required String storage,
    String? ram,
    String? color,
    required String category,
    String? imei,
    String? serialNumber,
    String? purchaseDate,
    required int purchasePriceCentimes,
    required int additionalExpensesCentimes,
    required int minSellingPriceCentimes,
    required int maxSellingPriceCentimes,
    int? batteryHealth,
    String? conditionNotes,
    required List<DeviceInspection> inspections,
  }) async {
    final existing = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('Device not found');
    if (existing.status == 'sold') {
      throw StateError(
        'Sold device history cannot be edited through ordinary inventory editing',
      );
    }

    final previousInspections = await getInspections(id);
    final incomingInspections = inspections
        .map(
          (inspection) => {
            'component': inspection.component,
            'condition': inspection.condition,
            'verification_source': inspection.verificationSource,
            'notes': inspection.notes,
          },
        )
        .toList();
    final changes = <String, Object?>{};
    void changed(String field, Object? before, Object? after) {
      if (before != after) changes[field] = after;
    }

    changed('brand', existing.brand, brand.trim());
    changed('model', existing.model, model.trim());
    changed('storage', existing.storage, storage.trim());
    changed('ram', existing.ram, ram?.trim());
    changed('color', existing.color, color?.trim());
    changed('category', existing.category, category);
    changed('imei', existing.imei, imei?.trim());
    changed('serial_number', existing.serialNumber, serialNumber?.trim());
    changed('purchase_date', existing.purchaseDate, purchaseDate);
    changed(
      'purchase_price_centimes',
      existing.purchasePriceCentimes,
      purchasePriceCentimes,
    );
    changed(
      'additional_expenses_centimes',
      existing.additionalExpensesCentimes,
      additionalExpensesCentimes,
    );
    changed(
      'min_selling_price_centimes',
      existing.minSellingPriceCentimes,
      minSellingPriceCentimes,
    );
    changed(
      'max_selling_price_centimes',
      existing.maxSellingPriceCentimes,
      maxSellingPriceCentimes,
    );
    changed('battery_health', existing.batteryHealth, batteryHealth);
    changed('condition_notes', existing.conditionNotes, conditionNotes?.trim());
    final priorInspectionData = previousInspections
        .map(
          (inspection) => {
            'component': inspection.component,
            'condition': inspection.condition,
            'verification_source': inspection.verificationSource,
            'notes': inspection.notes,
          },
        )
        .toList();
    if (jsonEncode(priorInspectionData) != jsonEncode(incomingInspections)) {
      changes['inspections'] = incomingInspections;
    }

    final now = DateTime.now();
    await _db.transaction(() async {
      await (_db.update(_db.devices)..where((d) => d.id.equals(id))).write(
        DevicesCompanion(
          brand: Value(brand.trim()),
          model: Value(model.trim()),
          storage: Value(storage.trim()),
          ram: Value(ram?.trim()),
          color: Value(color?.trim()),
          category: Value(category),
          imei: Value(imei?.trim()),
          serialNumber: Value(serialNumber?.trim()),
          purchaseDate: Value(purchaseDate),
          purchasePriceCentimes: Value(purchasePriceCentimes),
          additionalExpensesCentimes: Value(additionalExpensesCentimes),
          minSellingPriceCentimes: Value(minSellingPriceCentimes),
          maxSellingPriceCentimes: Value(maxSellingPriceCentimes),
          batteryHealth: Value(batteryHealth),
          conditionNotes: Value(conditionNotes?.trim()),
          version: Value(existing.version + 1),
          updatedAt: Value(now),
        ),
      );

      await (_db.delete(
        _db.deviceChecks,
      )..where((c) => c.deviceId.equals(id))).go();
      for (final inspection in inspections) {
        await _db
            .into(_db.deviceChecks)
            .insert(
              DeviceChecksCompanion.insert(
                id: _uuid.v4(),
                deviceId: id,
                component: inspection.component,
                condition: inspection.condition,
                verificationSource: inspection.verificationSource,
                notes: Value(inspection.notes),
                updatedAt: Value(now),
              ),
            );
      }

      await _addActivity(
        storeId: existing.storeId,
        userId: userId,
        entityId: id,
        eventType: 'device_updated',
        metadata: {'version': existing.version + 1},
      );
      if (changes.isNotEmpty) {
        await _enqueueCreateOrUpdate(
          entityId: id,
          operationType: 'update',
          payload: {'base_version': existing.serverVersion, 'changes': changes},
        );
      }
    });

    return (await getDevice(id))!;
  }

  Future<List<DeviceRecord>> listDevices(
    String storeId, [
    DeviceFilter? filter,
  ]) async {
    var query = _db.select(_db.devices)
      ..where((d) => d.storeId.equals(storeId) & d.deletedAt.isNull());
    final rows = await query.get();
    final q = filter?.query?.trim().toLowerCase();
    var result = rows.map(_mapDevice).toList();
    if (filter?.status != null) {
      result = result.where((d) => d.status == filter!.status!.name).toList();
    }
    if (filter?.category != null) {
      final category = filter!.category == DeviceCategory.newDevice
          ? 'new'
          : filter.category == DeviceCategory.used
          ? 'used'
          : 'refurbished';
      result = result.where((d) => d.category == category).toList();
    }
    if (filter?.brand?.trim().isNotEmpty == true) {
      result = result
          .where(
            (d) => d.brand.toLowerCase() == filter!.brand!.trim().toLowerCase(),
          )
          .toList();
    }
    if (q != null && q.isNotEmpty) {
      result = result.where((d) {
        return d.internalCode.toLowerCase().contains(q) ||
            d.brand.toLowerCase().contains(q) ||
            d.model.toLowerCase().contains(q) ||
            d.storage.toLowerCase().contains(q) ||
            (d.imei?.toLowerCase().contains(q) ?? false) ||
            (d.conditionNotes?.toLowerCase().contains(q) ?? false);
      }).toList();
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  Future<DeviceRecord?> getDevice(String id) async {
    final row = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    return row == null ? null : _mapDevice(row);
  }

  Future<List<DeviceInspection>> getInspections(String deviceId) async {
    final rows = await (_db.select(
      _db.deviceChecks,
    )..where((c) => c.deviceId.equals(deviceId))).get();
    return rows
        .map(
          (row) => DeviceInspection(
            component: row.component,
            condition: row.condition,
            verificationSource: row.verificationSource,
            notes: row.notes,
          ),
        )
        .toList();
  }

  Future<void> changeStatus({
    required String id,
    required String userId,
    required DeviceStatus status,
  }) async {
    final existing = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('Device not found');

    await _db.transaction(() async {
      await (_db.update(_db.devices)..where((d) => d.id.equals(id))).write(
        DevicesCompanion(
          status: Value(status.name),
          version: Value(existing.version + 1),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _addActivity(
        storeId: existing.storeId,
        userId: userId,
        entityId: id,
        eventType: 'device_status_changed',
        metadata: {
          'from': existing.status,
          'to': status.name,
          'version': existing.version + 1,
        },
      );
      await _enqueueCreateOrUpdate(
        entityId: id,
        operationType: 'update',
        payload: {
          'base_version': existing.serverVersion,
          'changes': {'status': status.name},
        },
      );
    });
  }

  Future<void> archiveDevice({
    required String id,
    required String userId,
  }) async {
    final existing = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    if (existing == null) throw StateError('Device not found');
    if (existing.status == 'sold') {
      throw StateError('Sold device history cannot be deleted');
    }

    await (_db.update(_db.devices)..where((d) => d.id.equals(id))).write(
      DevicesCompanion(
        deletedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
        version: Value(existing.version + 1),
      ),
    );
    await _addActivity(
      storeId: existing.storeId,
      userId: userId,
      entityId: id,
      eventType: 'device_archived',
      metadata: {'version': existing.version + 1},
    );
    await _enqueueCreateOrUpdate(
      entityId: id,
      operationType: 'archive',
      payload: {'base_version': existing.serverVersion},
    );
  }

  Future<List<DeviceImageRecord>> getImages(String deviceId) async {
    final rows =
        await (_db.select(_db.deviceImages)
              ..where((i) => i.deviceId.equals(deviceId))
              ..orderBy([(i) => OrderingTerm(expression: i.sortOrder)]))
            .get();
    return rows
        .map(
          (row) => DeviceImageRecord(
            id: row.id,
            localPath: row.localPath ?? '',
            isPrimary: row.isPrimary,
            sortOrder: row.sortOrder,
          ),
        )
        .toList();
  }

  Future<void> setImages(String deviceId, List<String> localPaths) async {
    await (_db.delete(
      _db.deviceImages,
    )..where((i) => i.deviceId.equals(deviceId))).go();
    for (var index = 0; index < localPaths.length; index++) {
      await _db
          .into(_db.deviceImages)
          .insert(
            DeviceImagesCompanion.insert(
              id: _uuid.v4(),
              deviceId: deviceId,
              localPath: Value(localPaths[index]),
              isPrimary: Value(index == 0),
              sortOrder: Value(index),
            ),
          );
      await _db
          .into(_db.syncOperations)
          .insert(
            SyncOperationsCompanion.insert(
              id: _uuid.v4(),
              entityType: 'device_image',
              entityId: deviceId,
              operationType: 'uploadImage',
              payload: jsonEncode({
                'device_id': deviceId,
                'local_path': localPaths[index],
                'is_primary': index == 0,
                'sort_order': index,
              }),
              status: const Value('pending'),
              retryCount: const Value(0),
              createdAt: Value(DateTime.now()),
            ),
          );
    }
  }

  DeviceRecord _mapDevice(Device row) {
    return DeviceRecord(
      id: row.id,
      storeId: row.storeId,
      internalCode: row.internalCode,
      brand: row.brand,
      model: row.model,
      storage: row.storage,
      ram: row.ram,
      color: row.color,
      category: row.category,
      imei: row.imei,
      serialNumber: row.serialNumber,
      purchaseDate: row.purchaseDate,
      purchasePriceCentimes: row.purchasePriceCentimes,
      additionalExpensesCentimes: row.additionalExpensesCentimes,
      minSellingPriceCentimes: row.minSellingPriceCentimes,
      maxSellingPriceCentimes: row.maxSellingPriceCentimes,
      batteryHealth: row.batteryHealth,
      conditionNotes: row.conditionNotes,
      status: row.status,
      version: row.version,
      createdBy: row.createdBy,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  Future<void> _addActivity({
    required String storeId,
    required String userId,
    required String entityId,
    required String eventType,
    required Map<String, Object?> metadata,
  }) async {
    await _db
        .into(_db.activityLogs)
        .insert(
          ActivityLogsCompanion.insert(
            id: _uuid.v4(),
            storeId: storeId,
            userId: userId,
            entityType: 'device',
            entityId: entityId,
            eventType: eventType,
            metadata: Value(jsonEncode(metadata)),
            createdAt: Value(DateTime.now()),
          ),
        );
  }

  Future<void> _enqueueCreateOrUpdate({
    required String entityId,
    required String operationType,
    required Map<String, Object?> payload,
  }) async {
    await _db
        .into(_db.syncOperations)
        .insert(
          SyncOperationsCompanion.insert(
            id: _uuid.v4(),
            entityType: 'device',
            entityId: entityId,
            operationType: operationType,
            payload: jsonEncode(payload),
            status: const Value('pending'),
            retryCount: const Value(0),
            createdAt: Value(DateTime.now()),
          ),
        );
  }
}

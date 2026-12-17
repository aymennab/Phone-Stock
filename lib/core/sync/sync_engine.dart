import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../network/server_api.dart';

class SyncEngine {
  SyncEngine(this._db, {required this.storeId, ServerApi? api})
    : _api = api ?? ServerApi();

  final AppDatabase _db;
  final String storeId;
  final ServerApi _api;
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _retryTimer;
  bool _running = false;
  String? _clientId;
  static const _uuid = Uuid();

  void start() {
    _subscription ??= Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((result) => result != ConnectivityResult.none)) {
        unawaited(synchronize());
      }
    });
    _retryTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(synchronize());
    });
    unawaited(synchronize());
  }

  Future<void> close() async {
    await _subscription?.cancel();
    _subscription = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  Future<SyncSummary> synchronize() async {
    if (_running)
      return const SyncSummary(
        pending: 0,
        uploaded: 0,
        conflicts: 0,
        failed: 0,
      );
    _running = true;
    var uploaded = 0;
    var conflicts = 0;
    var failed = 0;
    var downloaded = 0;
    try {
      await (_db.update(_db.syncOperations)
            ..where((o) => o.status.equals('uploading')))
          .write(const SyncOperationsCompanion(status: Value('pending')));
      final preferences = await SharedPreferences.getInstance();
      await _queueLegacyLocalData(preferences);
      if (!await _api.isAvailable()) {
        return SyncSummary(
          pending: await _pendingCount(),
          uploaded: 0,
          conflicts: 0,
          failed: 0,
          serverAvailable: false,
        );
      }

      final pending =
          await (_db.select(_db.syncOperations)
                ..where(
                  (o) =>
                      o.status.isIn(['pending', 'failed']) &
                      (o.nextRetryAt.isNull() |
                          o.nextRetryAt.isSmallerOrEqualValue(DateTime.now())),
                )
                ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
              .get();
      for (final operation in pending) {
        final device = await _deviceForOperation(operation);
        if (device == null || device.storeId != storeId) continue;
        final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
        await (_db.update(_db.syncOperations)
              ..where((o) => o.id.equals(operation.id)))
            .write(const SyncOperationsCompanion(status: Value('uploading')));
        try {
          Map<String, dynamic> result;
          if (operation.operationType == 'uploadImage') {
            final localPath = payload['local_path'] as String?;
            if (localPath == null || !await File(localPath).exists()) {
              throw const ServerApiException('ملف الصورة المحلي غير موجود');
            }
            final localFile = File(localPath);
            final expectedDigest = sha256
                .convert(await localFile.readAsBytes())
                .toString();
            final imageResult = await _api.uploadImage(
              device.id,
              localFile,
              operationId: operation.id,
              clientId: _clientId!,
              isPrimary: payload['is_primary'] == true,
              sortOrder: payload['sort_order'] as int? ?? 0,
            );
            if (imageResult['sha256'] != expectedDigest) {
              throw const ServerApiException(
                'لم يطابق الملف المخزن نتيجة رفع الصورة',
              );
            }
            final serverImageId = imageResult['id'] as String?;
            if (serverImageId != null) {
              await (_db.update(
                _db.deviceImages,
              )..where((i) => i.localPath.equals(localPath))).write(
                DeviceImagesCompanion(storagePath: Value(serverImageId)),
              );
            }
            result = {'status': 'accepted', ...imageResult};
          } else {
            final response = await _api.post(
              '/sync/push',
              body: {
                'operations': [
                  {
                    'id': operation.id,
                    'client_id': _clientId,
                    'store_id': device.storeId,
                    'entity_type': operation.entityType,
                    'entity_id': device.id,
                    'operation_type': operation.operationType,
                    'base_version': payload['base_version'] ?? 0,
                    'payload': payload,
                  },
                ],
              },
            );
            final results = response['results'] as List<dynamic>;
            result = Map<String, dynamic>.from(results.first as Map);
          }
          final status = result['status'];
          if (status == 'accepted') {
            await (_db.update(
              _db.syncOperations,
            )..where((o) => o.id.equals(operation.id))).write(
              SyncOperationsCompanion(
                status: const Value('synced'),
                error: const Value(null),
                nextRetryAt: const Value(null),
              ),
            );
            final remoteVersion = result['version'];
            if (remoteVersion is int) {
              final current = await (_db.select(
                _db.devices,
              )..where((row) => row.id.equals(device.id))).getSingleOrNull();
              if (current != null) {
                await (_db.update(
                  _db.devices,
                )..where((row) => row.id.equals(device.id))).write(
                  DevicesCompanion(
                    version: Value(
                      current.version > remoteVersion
                          ? current.version
                          : remoteVersion,
                    ),
                    serverVersion: Value(remoteVersion),
                  ),
                );
              }
            }
            uploaded++;
          } else if (status == 'conflict') {
            await (_db.update(
              _db.syncOperations,
            )..where((o) => o.id.equals(operation.id))).write(
              SyncOperationsCompanion(
                status: const Value('conflict'),
                nextRetryAt: const Value(null),
                error: Value(
                  jsonEncode({
                    'reason': result['reason']?.toString() ?? 'Server conflict',
                    'conflict_id': result['conflict_id'],
                    'server_snapshot': result['server_snapshot'],
                  }),
                ),
              ),
            );
            conflicts++;
          } else {
            await _markFailed(
              operation,
              result['error']?.toString() ??
                  result['reason']?.toString() ??
                  'Server rejected the operation',
            );
            failed++;
          }
        } catch (error) {
          await _markFailed(operation, error.toString());
          failed++;
        }
      }

      final cursorKey = 'phonestock_sync_cursor_v2_$storeId';
      var cursor = preferences.getInt(cursorKey) ?? 0;
      final imagesChecked = <String>{};
      var hasMore = true;
      while (hasMore) {
        final page = await _api.get(
          '/sync/pull?store_id=${Uri.encodeQueryComponent(storeId)}&cursor=$cursor&limit=250',
        );
        final changes = page['changes'] as List<dynamic>;
        for (final rawChange in changes) {
          final change = Map<String, dynamic>.from(rawChange as Map);
          final snapshot = Map<String, dynamic>.from(change['device'] as Map);
          await _applyRemoteDevice(snapshot);
          await _applyRelatedSnapshot(change, snapshot['id'] as String);
          final deviceId = snapshot['id'] as String;
          if (imagesChecked.add(deviceId)) await _syncRemoteImages(deviceId);
          cursor = change['cursor'] as int;
          downloaded++;
        }
        hasMore = page['has_more'] == true;
        if (changes.isEmpty) break;
      }
      await preferences.setInt(cursorKey, cursor);
      if (failed == 0 && conflicts == 0 && (await _pendingCount()) == 0)
        await preferences.setString(
          'phonestock_last_sync_$storeId',
          DateTime.now().toUtc().toIso8601String(),
        );
      return SyncSummary(
        pending: await _pendingCount(),
        uploaded: uploaded,
        conflicts: conflicts,
        failed: failed,
        downloaded: downloaded,
        serverAvailable: true,
      );
    } catch (error) {
      return SyncSummary(
        pending: await _pendingCount(),
        uploaded: uploaded,
        conflicts: conflicts,
        failed: failed + 1,
        downloaded: downloaded,
        serverAvailable: true,
        error: error.toString(),
      );
    } finally {
      _running = false;
    }
  }

  Future<void> _queueLegacyLocalData(SharedPreferences preferences) async {
    final clientKey = 'phonestock_client_id';
    var clientId = preferences.getString(clientKey);
    if (clientId == null) {
      clientId = _uuid.v4();
      await preferences.setString(clientKey, clientId);
    }
    _clientId = clientId;
    final marker = 'phonestock_legacy_import_v1_${clientId}_$storeId';
    if (preferences.getBool(marker) == true) return;

    final devices = await (_db.select(
      _db.devices,
    )..where((device) => device.storeId.equals(storeId))).get();
    var sequence = 0;
    DateTime order() =>
        DateTime.utc(2000).add(Duration(microseconds: sequence++));
    String opId(String key) =>
        _uuid.v5(Namespace.url.value, '$clientId/$storeId/$key');

    Future<void> insertOperation({
      required String id,
      required String entityType,
      required String entityId,
      required String operationType,
      required Map<String, Object?> payload,
      required DateTime createdAt,
    }) async {
      await _db
          .into(_db.syncOperations)
          .insert(
            SyncOperationsCompanion.insert(
              id: id,
              entityType: entityType,
              entityId: entityId,
              operationType: operationType,
              payload: jsonEncode(payload),
              status: const Value('pending'),
              retryCount: const Value(0),
              createdAt: Value(createdAt),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }

    final allOperations = await _db.select(_db.syncOperations).get();
    for (final device in devices) {
      final inspections = await (_db.select(
        _db.deviceChecks,
      )..where((check) => check.deviceId.equals(device.id))).get();
      final hasDeviceCreate = allOperations.any(
        (operation) =>
            operation.entityType == 'device' &&
            operation.entityId == device.id &&
            operation.operationType == 'create',
      );
      if (!hasDeviceCreate) {
        await insertOperation(
          id: opId('device/${device.id}'),
          entityType: 'device',
          entityId: device.id,
          operationType: 'create',
          createdAt: DateTime.utc(2000),
          payload: {
            'base_version': 0,
            'internal_code': device.internalCode,
            'data': {
              'brand': device.brand,
              'model': device.model,
              'storage': device.storage,
              'ram': device.ram,
              'color': device.color,
              'category': device.category,
              'imei': device.imei,
              'serial_number': device.serialNumber,
              'purchase_date': device.purchaseDate,
              'purchase_price_centimes': device.purchasePriceCentimes,
              'additional_expenses_centimes': device.additionalExpensesCentimes,
              'min_selling_price_centimes': device.minSellingPriceCentimes,
              'max_selling_price_centimes': device.maxSellingPriceCentimes,
              'battery_health': device.batteryHealth,
              'condition_notes': device.conditionNotes,
              'inspections': inspections
                  .map(
                    (check) => {
                      'id': check.id,
                      'component': check.component,
                      'condition': check.condition,
                      'verification_source': check.verificationSource,
                      'notes': check.notes,
                    },
                  )
                  .toList(),
            },
          },
        );
      }

      final reservations =
          await (_db.select(_db.reservations)
                ..where((row) => row.deviceId.equals(device.id))
                ..orderBy([(row) => OrderingTerm.asc(row.reservedAt)]))
              .get();
      for (final reservation in reservations) {
        final existing = allOperations.any((operation) {
          if (operation.entityType != 'reservation' ||
              operation.entityId != device.id)
            return false;
          try {
            final payload =
                jsonDecode(operation.payload) as Map<String, dynamic>;
            return payload['reservation_id'] == reservation.id;
          } on FormatException {
            return false;
          } on TypeError {
            return false;
          }
        });
        if (existing) continue;
        await insertOperation(
          id: opId('reservation/create/${reservation.id}'),
          entityType: 'reservation',
          entityId: device.id,
          operationType: 'reserve',
          createdAt: order(),
          payload: {
            'base_version': 0,
            'reservation_id': reservation.id,
            'reserved_at': reservation.reservedAt.toIso8601String(),
            'customer_name': reservation.customerName,
            'expires_at': reservation.expiresAt?.toIso8601String(),
            'notes': reservation.notes,
            'status': 'active',
          },
        );
        if (reservation.status == 'cancelled' ||
            reservation.status == 'completed') {
          await insertOperation(
            id: opId('reservation/close/${reservation.id}'),
            entityType: 'reservation',
            entityId: device.id,
            operationType: 'cancelReservation',
            createdAt: order(),
            payload: {
              'base_version': 0,
              'reservation_id': reservation.id,
              'status': reservation.status,
            },
          );
        }
      }

      final sales =
          await (_db.select(_db.sales)
                ..where((row) => row.deviceId.equals(device.id))
                ..orderBy([(row) => OrderingTerm.asc(row.soldAt)]))
              .get();
      for (final sale in sales) {
        final hasSale = allOperations.any((operation) {
          if (operation.entityType != 'sale' || operation.entityId != device.id)
            return false;
          try {
            final payload =
                jsonDecode(operation.payload) as Map<String, dynamic>;
            return payload['sale_id'] == sale.id;
          } on FormatException {
            return false;
          } on TypeError {
            return false;
          }
        });
        if (hasSale) continue;
        await insertOperation(
          id: opId('sale/${sale.id}'),
          entityType: 'sale',
          entityId: device.id,
          operationType: 'sell',
          createdAt: order(),
          payload: {
            'base_version': 0,
            'sale_id': sale.id,
            'actual_selling_price_centimes': sale.actualSellingPriceCentimes,
            'sold_at': sale.soldAt.toIso8601String(),
            'notes': sale.notes,
          },
        );
      }
      if (sales.isEmpty &&
          (device.status == 'sold' || device.status == 'reserved')) {
        final hasPendingStateReview = allOperations.any(
          (operation) =>
              operation.entityType == 'device' &&
              operation.entityId == device.id &&
              operation.operationType == 'update',
        );
        if (!hasPendingStateReview) {
          await insertOperation(
            id: opId('device/unverified-status/${device.id}'),
            entityType: 'device',
            entityId: device.id,
            operationType: 'update',
            createdAt: order(),
            payload: {
              'base_version': 0,
              'changes': {'status': device.status},
            },
          );
        }
      }

      final expenses = await (_db.select(
        _db.expenses,
      )..where((row) => row.deviceId.equals(device.id))).get();
      for (final expense in expenses) {
        final hasExpense = allOperations.any((operation) {
          if (operation.entityType != 'expense' ||
              operation.entityId != device.id)
            return false;
          try {
            final payload =
                jsonDecode(operation.payload) as Map<String, dynamic>;
            return payload['expense_id'] == expense.id;
          } on FormatException {
            return false;
          } on TypeError {
            return false;
          }
        });
        if (hasExpense) continue;
        await insertOperation(
          id: opId('expense/${expense.id}'),
          entityType: 'expense',
          entityId: device.id,
          operationType: 'create',
          createdAt: order(),
          payload: {
            'base_version': expense.version,
            'expense_id': expense.id,
            'amount_centimes': expense.amountCentimes,
            'description': expense.description,
          },
        );
      }

      final images = await (_db.select(
        _db.deviceImages,
      )..where((image) => image.deviceId.equals(device.id))).get();
      for (final image in images) {
        final path = image.localPath;
        if (path == null ||
            image.storagePath != null ||
            !await File(path).exists())
          continue;
        final alreadyQueued = allOperations.any((operation) {
          if (operation.entityType != 'device_image' ||
              operation.entityId != device.id)
            return false;
          try {
            final payload =
                jsonDecode(operation.payload) as Map<String, dynamic>;
            return payload['local_path'] == path;
          } on FormatException {
            return false;
          } on TypeError {
            return false;
          }
        });
        if (alreadyQueued) continue;
        await insertOperation(
          id: opId('image/${image.id}'),
          entityType: 'device_image',
          entityId: device.id,
          operationType: 'uploadImage',
          createdAt: order(),
          payload: {
            'device_id': device.id,
            'local_path': path,
            'is_primary': image.isPrimary,
            'sort_order': image.sortOrder,
          },
        );
      }
    }
    await preferences.setBool(marker, true);
  }

  Future<int> _pendingCount() async {
    final rows = await (_db.select(
      _db.syncOperations,
    )..where((o) => o.status.isNotIn(['synced', 'superseded']))).get();
    var count = 0;
    for (final operation in rows) {
      if ((await _deviceForOperation(operation))?.storeId == storeId) count++;
    }
    return count;
  }

  Future<Device?> _deviceForOperation(SyncOperation operation) {
    return (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(operation.entityId))).getSingleOrNull();
  }

  Future<void> _markFailed(SyncOperation operation, String message) async {
    final exponent = operation.retryCount.clamp(0, 6);
    final retrySeconds = (5 * (1 << exponent)).clamp(5, 300);
    await (_db.update(
      _db.syncOperations,
    )..where((o) => o.id.equals(operation.id))).write(
      SyncOperationsCompanion(
        status: const Value('failed'),
        retryCount: Value(operation.retryCount + 1),
        error: Value(message),
        nextRetryAt: Value(DateTime.now().add(Duration(seconds: retrySeconds))),
      ),
    );
  }

  Future<void> _applyRemoteDevice(Map<String, dynamic> data) async {
    final id = data['id'] as String;
    final existing = await (_db.select(
      _db.devices,
    )..where((d) => d.id.equals(id))).getSingleOrNull();
    final pendingOperations =
        await (_db.select(_db.syncOperations)..where(
              (o) =>
                  o.entityId.equals(id) &
                  o.status.isIn(['pending', 'uploading', 'failed', 'conflict']),
            ))
            .get();
    final locallyChanged = <String>{};
    for (final operation in pendingOperations) {
      final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
      final changes = payload['changes'] as Map<String, dynamic>?;
      if (changes != null) locallyChanged.addAll(changes.keys);
      if (operation.operationType == 'create') {
        locallyChanged.addAll(
          (payload['data'] as Map<String, dynamic>? ?? {}).keys,
        );
      }
      if (operation.entityType == 'sale' ||
          operation.entityType == 'reservation')
        locallyChanged.add('status');
    }
    Object? remote(String field, Object? local) =>
        locallyChanged.contains(field) ? local : data[field];
    final status = locallyChanged.contains('status')
        ? existing?.status ?? data['status'] as String
        : data['status'] as String;
    final serverVersion = data['version'] as int? ?? 1;
    final createdAt =
        DateTime.tryParse(data['created_at']?.toString() ?? '') ??
        existing?.createdAt ??
        DateTime.now();
    final updatedAt =
        DateTime.tryParse(data['updated_at']?.toString() ?? '') ??
        DateTime.now();
    if (existing == null) {
      await _db
          .into(_db.devices)
          .insert(
            DevicesCompanion.insert(
              id: id,
              storeId: data['store_id'] as String,
              internalCode: data['internal_code'] as String,
              brand: data['brand']?.toString() ?? '',
              model: data['model']?.toString() ?? '',
              storage: data['storage']?.toString() ?? '',
              category: data['category']?.toString() ?? 'used',
              ram: Value(data['ram'] as String?),
              color: Value(data['color'] as String?),
              imei: Value(data['imei'] as String?),
              serialNumber: Value(data['serial_number'] as String?),
              purchaseDate: Value(data['purchase_date'] as String?),
              purchasePriceCentimes: Value(
                data['purchase_price_centimes'] as int? ?? 0,
              ),
              additionalExpensesCentimes: Value(
                data['additional_expenses_centimes'] as int? ?? 0,
              ),
              minSellingPriceCentimes: Value(
                data['min_selling_price_centimes'] as int? ?? 0,
              ),
              maxSellingPriceCentimes: Value(
                data['max_selling_price_centimes'] as int? ?? 0,
              ),
              batteryHealth: Value(data['battery_health'] as int?),
              conditionNotes: Value(data['condition_notes'] as String?),
              status: Value(status),
              version: Value(serverVersion),
              serverVersion: Value(serverVersion),
              createdBy: 'server',
              createdAt: Value(createdAt),
              updatedAt: Value(updatedAt),
            ),
          );
    } else {
      await (_db.update(_db.devices)..where((d) => d.id.equals(id))).write(
        DevicesCompanion(
          brand: Value(remote('brand', existing.brand) as String),
          model: Value(remote('model', existing.model) as String),
          storage: Value(remote('storage', existing.storage) as String),
          ram: Value(remote('ram', existing.ram) as String?),
          color: Value(remote('color', existing.color) as String?),
          category: Value(remote('category', existing.category) as String),
          imei: Value(remote('imei', existing.imei) as String?),
          serialNumber: Value(
            remote('serial_number', existing.serialNumber) as String?,
          ),
          purchaseDate: Value(
            remote('purchase_date', existing.purchaseDate) as String?,
          ),
          purchasePriceCentimes: Value(
            remote('purchase_price_centimes', existing.purchasePriceCentimes)
                    as int? ??
                0,
          ),
          additionalExpensesCentimes: Value(
            remote(
                  'additional_expenses_centimes',
                  existing.additionalExpensesCentimes,
                ) as int? ??
                0,
          ),
          minSellingPriceCentimes: Value(
            remote(
                  'min_selling_price_centimes',
                  existing.minSellingPriceCentimes,
                ) as int? ??
                0,
          ),
          maxSellingPriceCentimes: Value(
            remote(
                  'max_selling_price_centimes',
                  existing.maxSellingPriceCentimes,
                ) as int? ??
                0,
          ),
          batteryHealth: Value(
            remote('battery_health', existing.batteryHealth) as int?,
          ),
          conditionNotes: Value(
            remote('condition_notes', existing.conditionNotes) as String?,
          ),
          status: Value(status),
          version: Value(
            serverVersion > existing.version ? serverVersion : existing.version,
          ),
          serverVersion: Value(serverVersion),
          updatedAt: Value(updatedAt),
        ),
      );
    }
    if (!locallyChanged.contains('inspections') &&
        data['inspections'] is List) {
      await (_db.delete(
        _db.deviceChecks,
      )..where((c) => c.deviceId.equals(id))).go();
      for (final raw in data['inspections'] as List) {
        final inspection = Map<String, dynamic>.from(raw as Map);
        await _db
            .into(_db.deviceChecks)
            .insert(
              DeviceChecksCompanion.insert(
                id:
                    inspection['id']?.toString() ??
                    '${id}_${inspection['component']}',
                deviceId: id,
                component: inspection['component']?.toString() ?? '',
                condition: inspection['condition']?.toString() ?? 'unknown',
                verificationSource:
                    inspection['verification_source']?.toString() ?? 'unknown',
                notes: Value(inspection['notes'] as String?),
              ),
            );
      }
    }
  }

  DateTime _remoteDate(Object? value, [DateTime? fallback]) =>
      DateTime.tryParse(value?.toString() ?? '') ?? fallback ?? DateTime.now();

  Future<void> _applyRelatedSnapshot(
    Map<String, dynamic> change,
    String deviceId,
  ) async {
    for (final raw in change['sales'] as List? ?? const []) {
      final row = Map<String, dynamic>.from(raw as Map);
      final id = row['id'] as String;
      final existing = await (_db.select(
        _db.sales,
      )..where((sale) => sale.id.equals(id))).getSingleOrNull();
      if (existing != null) continue;
      await _db
          .into(_db.sales)
          .insert(
            SalesCompanion.insert(
              id: id,
              deviceId: deviceId,
              actualSellingPriceCentimes: Value(
                row['actual_selling_price_centimes'] as int?,
              ),
              soldAt: Value(_remoteDate(row['sold_at'])),
              soldBy: row['sold_by']?.toString() ?? 'server',
              notes: Value(row['notes'] as String?),
              version: Value(row['version'] as int? ?? 1),
            ),
          );
      final serverOperationId = row['operation_id']?.toString();
      if (serverOperationId != null && serverOperationId.isNotEmpty) {
        final existingOperation =
            await (_db.select(
                  _db.syncOperations,
                )..where((operation) => operation.id.equals(serverOperationId)))
                .getSingleOrNull();
        if (existingOperation == null) {
          await _db
              .into(_db.syncOperations)
              .insert(
                SyncOperationsCompanion.insert(
                  id: serverOperationId,
                  entityType: 'sale',
                  entityId: deviceId,
                  operationType: 'sell',
                  payload: jsonEncode({
                    'sale_id': id,
                    'actual_selling_price_centimes':
                        row['actual_selling_price_centimes'],
                    'server_import': true,
                  }),
                  status: const Value('synced'),
                  retryCount: const Value(0),
                ),
              );
        }
      }
    }

    final pending =
        await (_db.select(_db.syncOperations)..where(
              (operation) =>
                  operation.entityId.equals(deviceId) &
                  operation.status.isIn([
                    'pending',
                    'uploading',
                    'failed',
                    'conflict',
                  ]),
            ))
            .get();
    final pendingReservationIds = <String>{};
    for (final operation in pending.where(
      (row) => row.entityType == 'reservation',
    )) {
      final payload = jsonDecode(operation.payload) as Map<String, dynamic>;
      final reservationId = payload['reservation_id']?.toString();
      if (reservationId != null) pendingReservationIds.add(reservationId);
    }
    for (final raw in change['reservations'] as List? ?? const []) {
      final row = Map<String, dynamic>.from(raw as Map);
      final id = row['id'] as String;
      if (pendingReservationIds.contains(id)) continue;
      await _db
          .into(_db.reservations)
          .insertOnConflictUpdate(
            ReservationsCompanion.insert(
              id: id,
              deviceId: deviceId,
              customerName: Value(row['customer_name'] as String?),
              reservedAt: Value(_remoteDate(row['reserved_at'])),
              expiresAt: Value(
                DateTime.tryParse(row['expires_at']?.toString() ?? ''),
              ),
              notes: Value(row['notes'] as String?),
              status: Value(row['status']?.toString() ?? 'active'),
              createdBy: row['created_by']?.toString() ?? 'server',
            ),
          );
    }

    for (final raw in change['expenses'] as List? ?? const []) {
      final row = Map<String, dynamic>.from(raw as Map);
      final hasPendingEdit = pending
          .where((operation) => operation.entityType == 'expense')
          .any((operation) {
            try {
              final payload =
                  jsonDecode(operation.payload) as Map<String, dynamic>;
              return payload['expense_id']?.toString() == row['id']?.toString();
            } on FormatException {
              return false;
            } on TypeError {
              return false;
            }
          });
      if (hasPendingEdit) continue;
      await _db
          .into(_db.expenses)
          .insertOnConflictUpdate(
            ExpensesCompanion.insert(
              id: row['id'] as String,
              deviceId: deviceId,
              amountCentimes: row['amount_centimes'] as int,
              description: row['description']?.toString() ?? '',
              version: Value(row['version'] as int? ?? 1),
              createdAt: Value(_remoteDate(row['created_at'])),
            ),
          );
    }

    for (final raw in change['activity'] as List? ?? const []) {
      final row = Map<String, dynamic>.from(raw as Map);
      await _db
          .into(_db.activityLogs)
          .insert(
            ActivityLogsCompanion.insert(
              id: row['id'] as String,
              storeId: row['store_id'] as String,
              userId: row['user_id']?.toString() ?? 'server',
              entityType: row['entity_type']?.toString() ?? 'device',
              entityId: row['entity_id']?.toString() ?? deviceId,
              eventType: row['event_type']?.toString() ?? 'updated',
              metadata: Value(
                jsonEncode(row['metadata'] ?? <String, Object?>{}),
              ),
              createdAt: Value(_remoteDate(row['created_at'])),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  Future<void> _syncRemoteImages(String deviceId) async {
    final images = await _api.getList('/devices/$deviceId/images');
    final directory = await getApplicationDocumentsDirectory();
    final imageDirectory = Directory(p.join(directory.path, 'device_images'));
    await imageDirectory.create(recursive: true);
    for (final raw in images) {
      final image = Map<String, dynamic>.from(raw as Map);
      final imageId = image['id'] as String;
      final local = await (_db.select(
        _db.deviceImages,
      )..where((i) => i.storagePath.equals(imageId))).getSingleOrNull();
      if (local != null && local.localPath != null) {
        final localFile = File(local.localPath!);
        if (await localFile.exists()) {
          final localHash = sha256
              .convert(await localFile.readAsBytes())
              .toString();
          if (localHash == image['sha256']) continue;
        }
      }
      final response = await _api.downloadImage(
        image['download_path'] as String,
      );
      final digest = sha256.convert(response.bodyBytes).toString();
      if (digest != image['sha256']) {
        throw const ServerApiException('تعذر التحقق من سلامة ملف الصورة');
      }
      final target = File(p.join(imageDirectory.path, '$imageId.bin'));
      final downloadedHash = sha256.convert(response.bodyBytes).toString();
      if (downloadedHash != image['sha256']) {
        throw const ServerApiException('تعذر التحقق من سلامة ملف الصورة');
      }
      await target.writeAsBytes(response.bodyBytes, flush: true);
      if (local == null) {
        await _db
            .into(_db.deviceImages)
            .insert(
              DeviceImagesCompanion.insert(
                id: imageId,
                deviceId: deviceId,
                storagePath: Value(imageId),
                localPath: Value(target.path),
                isPrimary: Value(image['is_primary'] == true),
                sortOrder: Value(image['sort_order'] as int? ?? 0),
              ),
            );
      } else {
        await (_db.update(_db.deviceImages)
              ..where((i) => i.id.equals(local.id)))
            .write(DeviceImagesCompanion(localPath: Value(target.path)));
      }
    }
  }

  Future<List<SyncOperation>> pendingOperations() => (_db.select(
    _db.syncOperations,
  )..where((o) => o.status.isNotIn(['synced', 'superseded']))).get();

  Future<List<SyncOperation>> openConflicts() => (_db.select(
    _db.syncOperations,
  )..where((o) => o.status.equals('conflict'))).get();

  Future<void> resolveConflict({
    required String conflictId,
    required String resolution,
  }) async {
    if (resolution == 'retry') {
      await (_db.update(
        _db.syncOperations,
      )..where((o) => o.id.equals(conflictId))).write(
        const SyncOperationsCompanion(
          status: Value('pending'),
          error: Value(null),
          nextRetryAt: Value(null),
        ),
      );
      return;
    }
    final operation = await (_db.select(
      _db.syncOperations,
    )..where((o) => o.id.equals(conflictId))).getSingleOrNull();
    if (operation == null) throw StateError('Conflict operation not found');
    final details = jsonDecode(operation.error ?? '{}') as Map<String, dynamic>;
    final serverConflictId = details['conflict_id'] as String?;
    if (serverConflictId == null)
      throw StateError('Server conflict details are missing');
    final choice = resolution == 'keep-local' ? 'apply_client' : 'keep_server';
    await _api.post(
      '/sync/conflicts/$serverConflictId/resolve',
      body: {'resolution': choice},
    );
    await (_db.update(
      _db.syncOperations,
    )..where((o) => o.id.equals(conflictId))).write(
      SyncOperationsCompanion(
        status: Value(choice == 'apply_client' ? 'synced' : 'superseded'),
      ),
    );
  }
}

class SyncSummary {
  const SyncSummary({
    required this.pending,
    required this.uploaded,
    required this.conflicts,
    required this.failed,
    this.downloaded = 0,
    this.serverAvailable = true,
    this.error,
  });
  final int pending;
  final int uploaded;
  final int conflicts;
  final int failed;
  final int downloaded;
  final bool serverAvailable;
  final String? error;
}

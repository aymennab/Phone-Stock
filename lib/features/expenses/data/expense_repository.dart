import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

class ExpenseRepository {
  ExpenseRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<List<Expense>> listForDevice(String deviceId) =>
      (_db.select(_db.expenses)
            ..where((expense) => expense.deviceId.equals(deviceId))
            ..orderBy([(expense) => OrderingTerm.asc(expense.createdAt)]))
          .get();

  Future<void> add({
    required String deviceId,
    required String userId,
    required int amountCentimes,
    required String description,
  }) async {
    if (amountCentimes <= 0) throw ArgumentError('Amount must be positive');
    final cleanDescription = description.trim();
    if (cleanDescription.isEmpty)
      throw ArgumentError('Description is required');
    await _db.transaction(() async {
      final device = await (_db.select(
        _db.devices,
      )..where((row) => row.id.equals(deviceId))).getSingleOrNull();
      if (device == null) throw StateError('Device not found');
      final expenseId = _uuid.v4();
      final now = DateTime.now();
      final newTotal = device.additionalExpensesCentimes + amountCentimes;
      await _db
          .into(_db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: expenseId,
              deviceId: deviceId,
              amountCentimes: amountCentimes,
              description: cleanDescription,
              createdAt: Value(now),
            ),
          );
      await (_db.update(
        _db.devices,
      )..where((row) => row.id.equals(deviceId))).write(
        DevicesCompanion(
          additionalExpensesCentimes: Value(newTotal),
          version: Value(device.version + 1),
          updatedAt: Value(now),
        ),
      );
      await _activity(device.storeId, userId, expenseId, 'expense_added', {
        'device_id': deviceId,
        'amount_centimes': amountCentimes,
      });
      await _queue(deviceId, 'expense', 'create', {
        'base_version': device.serverVersion,
        'expense_id': expenseId,
        'amount_centimes': amountCentimes,
        'description': cleanDescription,
      }, now);
      await _queue(deviceId, 'device', 'update', {
        'base_version': device.serverVersion,
        'changes': {'additional_expenses_centimes': newTotal},
      }, now);
    });
  }

  Future<void> update({
    required String expenseId,
    required String userId,
    required int amountCentimes,
    required String description,
  }) async {
    if (amountCentimes <= 0) throw ArgumentError('Amount must be positive');
    final cleanDescription = description.trim();
    if (cleanDescription.isEmpty)
      throw ArgumentError('Description is required');
    await _db.transaction(() async {
      final expense = await (_db.select(
        _db.expenses,
      )..where((row) => row.id.equals(expenseId))).getSingleOrNull();
      if (expense == null) throw StateError('Expense not found');
      final device = await (_db.select(
        _db.devices,
      )..where((row) => row.id.equals(expense.deviceId))).getSingleOrNull();
      if (device == null) throw StateError('Device not found');
      final delta = amountCentimes - expense.amountCentimes;
      final newTotal = device.additionalExpensesCentimes + delta;
      final now = DateTime.now();
      await (_db.update(
        _db.expenses,
      )..where((row) => row.id.equals(expenseId))).write(
        ExpensesCompanion(
          amountCentimes: Value(amountCentimes),
          description: Value(cleanDescription),
          version: Value(expense.version + 1),
        ),
      );
      await (_db.update(
        _db.devices,
      )..where((row) => row.id.equals(device.id))).write(
        DevicesCompanion(
          additionalExpensesCentimes: Value(newTotal),
          version: Value(device.version + 1),
          updatedAt: Value(now),
        ),
      );
      await _activity(device.storeId, userId, expenseId, 'expense_updated', {
        'device_id': device.id,
        'amount_centimes': amountCentimes,
      });
      await _queue(device.id, 'expense', 'update', {
        'base_version': expense.version,
        'expense_id': expenseId,
        'amount_centimes': amountCentimes,
        'description': cleanDescription,
      }, now);
      await _queue(device.id, 'device', 'update', {
        'base_version': device.serverVersion,
        'changes': {'additional_expenses_centimes': newTotal},
      }, now);
    });
  }

  Future<void> _queue(
    String deviceId,
    String entityType,
    String operationType,
    Map<String, Object?> payload,
    DateTime createdAt,
  ) async {
    await _db
        .into(_db.syncOperations)
        .insert(
          SyncOperationsCompanion.insert(
            id: _uuid.v4(),
            entityType: entityType,
            entityId: deviceId,
            operationType: operationType,
            payload: jsonEncode(payload),
            status: const Value('pending'),
            retryCount: const Value(0),
            createdAt: Value(createdAt),
          ),
        );
  }

  Future<void> _activity(
    String storeId,
    String userId,
    String expenseId,
    String eventType,
    Map<String, Object?> metadata,
  ) => _db
      .into(_db.activityLogs)
      .insert(
        ActivityLogsCompanion.insert(
          id: _uuid.v4(),
          storeId: storeId,
          userId: userId,
          entityType: 'expense',
          entityId: expenseId,
          eventType: eventType,
          metadata: Value(jsonEncode(metadata)),
        ),
      );
}

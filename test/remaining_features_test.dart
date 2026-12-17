import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:phonestock/core/database/app_database.dart';
import 'package:phonestock/features/inventory/data/device_inventory_repository.dart';
import 'package:phonestock/features/reservations/data/reservation_repository.dart';
import 'package:phonestock/features/sales/data/sales_repository.dart';
import 'package:phonestock/features/expenses/data/expense_repository.dart';
import 'package:phonestock/features/reports/data/report_repository.dart';
import 'package:phonestock/features/qr/data/qr_service.dart';
import 'package:phonestock/core/backup/backup_service.dart';

void main() {
  late AppDatabase database;
  late DeviceInventoryRepository devices;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    await database
        .into(database.stores)
        .insert(StoresCompanion.insert(id: 'store-1', name: 'اختبار'));
    devices = DeviceInventoryRepository(database);
  });

  tearDown(() async => database.close());

  test(
    'reservation is atomic and cancellation restores availability',
    () async {
      final device = await devices.createDevice(
        storeId: 'store-1',
        createdBy: 'user-1',
        brand: 'Apple',
        model: 'iPhone',
        storage: '128GB',
        category: 'used',
        purchasePriceCentimes: 5000000,
        additionalExpensesCentimes: 100000,
        minSellingPriceCentimes: 6000000,
        maxSellingPriceCentimes: 6500000,
        inspections: const [],
      );
      final reservations = ReservationRepository(database);

      final reservation = await reservations.createReservation(
        deviceId: device.id,
        userId: 'user-1',
        customerName: 'عميل',
        expiresAt: DateTime.now().add(const Duration(days: 2)),
      );
      expect(reservation.status, 'active');
      expect((await devices.getDevice(device.id))!.status, 'reserved');

      await reservations.cancelReservation(
        reservationId: reservation.id,
        userId: 'user-1',
      );
      expect((await devices.getDevice(device.id))!.status, 'available');
    },
  );

  test('duplicate sale is prevented and actual profit uses centimes', () async {
    final device = await devices.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Samsung',
      model: 'S24',
      storage: '256GB',
      category: 'new',
      purchasePriceCentimes: 6000000,
      additionalExpensesCentimes: 200000,
      minSellingPriceCentimes: 7000000,
      maxSellingPriceCentimes: 7500000,
      inspections: const [],
    );
    final sales = SalesRepository(database);

    await sales.sellDevice(
      deviceId: device.id,
      userId: 'user-1',
      actualSellingPriceCentimes: 7800000,
    );
    await expectLater(
      sales.sellDevice(
        deviceId: device.id,
        userId: 'user-1',
        actualSellingPriceCentimes: 7900000,
      ),
      throwsStateError,
    );
    expect((await devices.getDevice(device.id))!.status, 'sold');

    final report = await ReportRepository(database).loadReport('store-1');
    expect(report.todaySalesCentimes, 7800000);
    expect(report.todayProfitCentimes, 1600000);
  });

  test('sale without price does not invent realized profit', () async {
    final device = await devices.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Xiaomi',
      model: '13',
      storage: '128GB',
      category: 'used',
      purchasePriceCentimes: 3000000,
      additionalExpensesCentimes: 100000,
      minSellingPriceCentimes: 3500000,
      maxSellingPriceCentimes: 4000000,
      inspections: const [],
    );
    await SalesRepository(database).sellDevice(
      deviceId: device.id,
      userId: 'user-1',
      actualSellingPriceCentimes: null,
    );

    final report = await ReportRepository(database).loadReport('store-1');
    expect(report.todaySalesCentimes, 0);
    expect(report.todayProfitCentimes, 0);
    expect(report.unknownProfitCount, 1);
    expect(
      (await SalesRepository(database).listSales()).single.syncStatus,
      'pending',
    );
  });

  test(
    'expense entries are durable locally and queue both item and total cost',
    () async {
      final device = await devices.createDevice(
        storeId: 'store-1',
        createdBy: 'user-1',
        brand: 'Apple',
        model: '15',
        storage: '128GB',
        category: 'used',
        purchasePriceCentimes: 1000000,
        additionalExpensesCentimes: 10000,
        minSellingPriceCentimes: 1200000,
        maxSellingPriceCentimes: 1300000,
        inspections: const [],
      );
      final expenses = ExpenseRepository(database);
      await expenses.add(
        deviceId: device.id,
        userId: 'user-1',
        amountCentimes: 2500,
        description: 'حماية الشاشة',
      );
      expect(
        (await expenses.listForDevice(device.id)).single.amountCentimes,
        2500,
      );
      expect(
        (await devices.getDevice(device.id))!.additionalExpensesCentimes,
        12500,
      );

      await expenses.update(
        expenseId: (await expenses.listForDevice(device.id)).single.id,
        userId: 'user-1',
        amountCentimes: 4000,
        description: 'زجاج حماية',
      );
      expect((await expenses.listForDevice(device.id)).single.version, 2);
      expect(
        (await devices.getDevice(device.id))!.additionalExpensesCentimes,
        14000,
      );
      final queue = await (database.select(
        database.syncOperations,
      )..where((operation) => operation.entityId.equals(device.id))).get();
      expect(
        queue.where((operation) => operation.entityType == 'expense'),
        hasLength(2),
      );
    },
  );

  test('QR payload encodes opaque device code and offline lookup succeeds', () {
    final service = QrService(database);
    expect(service.encodeDevice('PH-0001'), 'phonestock://device/PH-0001');
    expect(service.decodeDevice('phonestock://device/PH-0001'), 'PH-0001');
    expect(service.decodeDevice('imei=123456'), isNull);
  });

  test('backup restore rejects archive paths outside its image folder', () {
    expect(
      BackupService.validateArchiveEntryName('device_images/a.jpg'),
      'device_images/a.jpg',
    );
    expect(
      BackupService.validateArchiveEntryName('phonestock.sqlite'),
      'phonestock.sqlite',
    );
    for (final path in [
      '../outside.txt',
      'device_images/../../outside.txt',
      '/tmp/outside.txt',
      r'device_images\\outside.txt',
      'other/file.txt',
    ]) {
      expect(
        () => BackupService.validateArchiveEntryName(path),
        throwsFormatException,
        reason: 'should reject $path',
      );
    }
  });

  test('durable sync and activity queues are created locally', () async {
    final device = await devices.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Google',
      model: 'Pixel',
      storage: '128GB',
      category: 'used',
      purchasePriceCentimes: 2500000,
      additionalExpensesCentimes: 100000,
      minSellingPriceCentimes: 3000000,
      maxSellingPriceCentimes: 3200000,
      inspections: const [],
    );

    final operations = await (database.select(
      database.syncOperations,
    )..where((o) => o.entityId.equals(device.id))).get();
    final activity = await (database.select(
      database.activityLogs,
    )..where((a) => a.entityId.equals(device.id))).get();

    expect(operations, isNotEmpty);
    expect(activity, isNotEmpty);
  });
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:phonestock/core/database/app_database.dart';
import 'package:phonestock/features/inventory/data/device_inventory_repository.dart';
import 'package:phonestock/features/inventory/domain/device_inventory_models.dart';
import 'package:phonestock/features/inventory/domain/financial_calculations.dart';

void main() {
  late AppDatabase database;
  late DeviceInventoryRepository repository;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    await database
        .into(database.stores)
        .insert(StoresCompanion.insert(id: 'store-1', name: 'متجر الاختبار'));
    repository = DeviceInventoryRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('creates and retrieves an independent local device', () async {
    final device = await repository.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Apple',
      model: 'iPhone 13',
      storage: '128GB',
      category: 'used',
      purchasePriceCentimes: 6500000,
      additionalExpensesCentimes: 500000,
      minSellingPriceCentimes: 7800000,
      maxSellingPriceCentimes: 8200000,
      batteryHealth: 87,
      conditionNotes: 'خدوش بسيطة',
      inspections: const [
        DeviceInspection(
          component: 'البطارية',
          condition: 'يعمل',
          verificationSource: 'verified',
        ),
      ],
    );

    expect(device.internalCode, 'PH-0001');
    expect(device.brand, 'Apple');
    expect(device.purchasePriceCentimes, 6500000);
    expect(await repository.getDevice(device.id), isNotNull);
  });

  test('edits a device and increments its version', () async {
    final device = await repository.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Samsung',
      model: 'S23',
      storage: '256GB',
      category: 'new',
      purchasePriceCentimes: 5000000,
      additionalExpensesCentimes: 100000,
      minSellingPriceCentimes: 6000000,
      maxSellingPriceCentimes: 6500000,
      inspections: const [],
    );

    final edited = await repository.updateDevice(
      id: device.id,
      userId: 'user-1',
      brand: 'Samsung',
      model: 'S23 Ultra',
      storage: '512GB',
      category: 'new',
      purchasePriceCentimes: 5200000,
      additionalExpensesCentimes: 100000,
      minSellingPriceCentimes: 6200000,
      maxSellingPriceCentimes: 6800000,
      inspections: const [],
    );

    expect(edited.model, 'S23 Ultra');
    expect(edited.storage, '512GB');
    expect(edited.version, 2);
  });

  test(
    'searches devices and changes status without deleting sold history',
    () async {
      final device = await repository.createDevice(
        storeId: 'store-1',
        createdBy: 'user-1',
        brand: 'Google',
        model: 'Pixel 8',
        storage: '128GB',
        category: 'used',
        purchasePriceCentimes: 4000000,
        additionalExpensesCentimes: 200000,
        minSellingPriceCentimes: 5000000,
        maxSellingPriceCentimes: 5500000,
        inspections: const [],
      );

      await repository.changeStatus(
        id: device.id,
        userId: 'user-1',
        status: DeviceStatus.reserved,
      );
      var found = await repository.listDevices(
        'store-1',
        const DeviceFilter(query: 'pixel', status: DeviceStatus.reserved),
      );
      expect(found, hasLength(1));

      await repository.changeStatus(
        id: device.id,
        userId: 'user-1',
        status: DeviceStatus.sold,
      );
      found = await repository.listDevices(
        'store-1',
        const DeviceFilter(status: DeviceStatus.sold),
      );
      expect(found, hasLength(1));

      await expectLater(
        repository.archiveDevice(id: device.id, userId: 'user-1'),
        throwsStateError,
      );
    },
  );

  test('stores and retrieves multiple local image references', () async {
    final device = await repository.createDevice(
      storeId: 'store-1',
      createdBy: 'user-1',
      brand: 'Xiaomi',
      model: 'Redmi Note',
      storage: '128GB',
      category: 'used',
      purchasePriceCentimes: 1000000,
      additionalExpensesCentimes: 0,
      minSellingPriceCentimes: 1400000,
      maxSellingPriceCentimes: 1500000,
      inspections: const [],
    );

    await repository.setImages(device.id, ['/tmp/a.jpg', '/tmp/b.jpg']);
    final images = await repository.getImages(device.id);

    expect(images, hasLength(2));
    expect(images.first.isPrimary, isTrue);
  });

  test(
    'uses integer-centime financial calculations and unknown realized profit',
    () {
      expect(
        InventoryFinancialCalculations.totalCost(
          purchasePrice: 6500000,
          additionalExpenses: 500000,
        ),
        7000000,
      );
      expect(
        InventoryFinancialCalculations.expectedMinimumMargin(
          minimumSellingPrice: 7800000,
          purchasePrice: 6500000,
          additionalExpenses: 500000,
        ),
        800000,
      );
      expect(
        InventoryFinancialCalculations.realizedProfit(
          actualSellingPrice: 8500000,
          purchasePrice: 6500000,
          additionalExpenses: 500000,
        ),
        1500000,
      );
      expect(
        InventoryFinancialCalculations.realizedProfit(
          actualSellingPrice: null,
          purchasePrice: 6500000,
          additionalExpenses: 500000,
        ),
        isNull,
      );
    },
  );
}

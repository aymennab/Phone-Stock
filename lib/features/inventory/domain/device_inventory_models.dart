enum DeviceStatus { available, reserved, sold }

enum DeviceCategory { newDevice, used, refurbished }

class DeviceInspection {
  const DeviceInspection({
    required this.component,
    required this.condition,
    required this.verificationSource,
    this.notes,
  });

  final String component;
  final String condition;
  final String verificationSource;
  final String? notes;
}

class DeviceImageRecord {
  const DeviceImageRecord({
    required this.id,
    required this.localPath,
    required this.isPrimary,
    required this.sortOrder,
  });

  final String id;
  final String localPath;
  final bool isPrimary;
  final int sortOrder;
}

class DeviceRecord {
  const DeviceRecord({
    required this.id,
    required this.storeId,
    required this.internalCode,
    required this.brand,
    required this.model,
    required this.storage,
    this.ram,
    this.color,
    required this.category,
    this.imei,
    this.serialNumber,
    this.purchaseDate,
    required this.purchasePriceCentimes,
    required this.additionalExpensesCentimes,
    required this.minSellingPriceCentimes,
    required this.maxSellingPriceCentimes,
    this.batteryHealth,
    this.conditionNotes,
    required this.status,
    required this.version,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.originalBox = false,
    this.chargerAvailable = false,
    this.accessories,
    this.deletedAt,
  });

  final String id;
  final String storeId;
  final String internalCode;
  final String brand;
  final String model;
  final String storage;
  final String? ram;
  final String? color;
  final String category;
  final String? imei;
  final String? serialNumber;
  final String? purchaseDate;
  final int purchasePriceCentimes;
  final int additionalExpensesCentimes;
  final int minSellingPriceCentimes;
  final int maxSellingPriceCentimes;
  final int? batteryHealth;
  final String? conditionNotes;
  final String status;
  final int version;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool originalBox;
  final bool chargerAvailable;
  final String? accessories;
  final DateTime? deletedAt;

  int get totalCostCentimes =>
      purchasePriceCentimes + additionalExpensesCentimes;
  int get expectedMinimumMarginCentimes =>
      minSellingPriceCentimes - totalCostCentimes;
  int get expectedMaximumMarginCentimes =>
      maxSellingPriceCentimes - totalCostCentimes;
}

class DeviceFilter {
  const DeviceFilter({this.query, this.status, this.category, this.brand});

  final String? query;
  final DeviceStatus? status;
  final DeviceCategory? category;
  final String? brand;
}

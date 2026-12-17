import '../../../core/database/app_database.dart';

class PhoneStockReport {
  const PhoneStockReport({
    required this.available,
    required this.reserved,
    required this.sold,
    required this.activePurchaseCost,
    required this.expectedMinimumValue,
    required this.expectedMaximumValue,
    required this.todaySalesCentimes,
    required this.monthSalesCentimes,
    required this.todayProfitCentimes,
    required this.monthProfitCentimes,
    required this.unknownProfitCount,
  });
  final int available;
  final int reserved;
  final int sold;
  final int activePurchaseCost;
  final int expectedMinimumValue;
  final int expectedMaximumValue;
  final int todaySalesCentimes;
  final int monthSalesCentimes;
  final int todayProfitCentimes;
  final int monthProfitCentimes;
  final int unknownProfitCount;

  int get expectedMinimumMargin => expectedMinimumValue - activePurchaseCost;
  int get expectedMaximumMargin => expectedMaximumValue - activePurchaseCost;
}

class ReportRepository {
  ReportRepository(this._db);
  final AppDatabase _db;

  Future<PhoneStockReport> loadReport(String storeId) async {
    final devices = await (_db.select(
      _db.devices,
    )..where((d) => d.storeId.equals(storeId))).get();
    final active = devices.where((d) => d.deletedAt == null).toList();
    final available = active.where((d) => d.status == 'available').length;
    final reserved = active.where((d) => d.status == 'reserved').length;
    final sold = active.where((d) => d.status == 'sold').length;
    final activeDevices = active.where((d) => d.status != 'sold').toList();

    var activePurchaseCost = 0;
    var expectedMinimumValue = 0;
    var expectedMaximumValue = 0;
    for (final device in activeDevices) {
      activePurchaseCost +=
          device.purchasePriceCentimes + device.additionalExpensesCentimes;
      expectedMinimumValue += device.minSellingPriceCentimes;
      expectedMaximumValue += device.maxSellingPriceCentimes;
    }

    final now = DateTime.now();
    final startToday = DateTime(now.year, now.month, now.day);
    final startMonth = DateTime(now.year, now.month);
    final sales = await _db.select(_db.sales).get();

    var todaySales = 0;
    var monthSales = 0;
    var todayProfit = 0;
    var monthProfit = 0;
    var unknownProfitCount = 0;

    for (final sale in sales) {
      final device = devices.where((d) => d.id == sale.deviceId).firstOrNull;
      if (device == null) continue;
      final actual = sale.actualSellingPriceCentimes;
      if (actual == null) unknownProfitCount++;
      if (actual != null) {
        final profit =
            actual -
            device.purchasePriceCentimes -
            device.additionalExpensesCentimes;
        if (!sale.soldAt.isBefore(startToday)) {
          todaySales += actual;
          todayProfit += profit;
        }
        if (!sale.soldAt.isBefore(startMonth)) {
          monthSales += actual;
          monthProfit += profit;
        }
      }
    }

    return PhoneStockReport(
      available: available,
      reserved: reserved,
      sold: sold,
      activePurchaseCost: activePurchaseCost,
      expectedMinimumValue: expectedMinimumValue,
      expectedMaximumValue: expectedMaximumValue,
      todaySalesCentimes: todaySales,
      monthSalesCentimes: monthSales,
      todayProfitCentimes: todayProfit,
      monthProfitCentimes: monthProfit,
      unknownProfitCount: unknownProfitCount,
    );
  }
}

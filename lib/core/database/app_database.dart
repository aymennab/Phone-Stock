import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

class Stores extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get currency => text().withDefault(const Constant('DZD'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class StoreMembers extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get userId => text()();
  TextColumn get role => text().withDefault(const Constant('partner'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Devices extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get internalCode => text().unique()();
  TextColumn get brand => text()();
  TextColumn get model => text()();
  TextColumn get storage => text()();
  TextColumn get ram => text().nullable()();
  TextColumn get color => text().nullable()();
  TextColumn get category => text()();
  TextColumn get imei => text().nullable()();
  TextColumn get serialNumber => text().nullable()();
  TextColumn get purchaseDate => text().nullable()();
  IntColumn get purchasePriceCentimes =>
      integer().withDefault(const Constant(0))();
  IntColumn get additionalExpensesCentimes =>
      integer().withDefault(const Constant(0))();
  IntColumn get minSellingPriceCentimes =>
      integer().withDefault(const Constant(0))();
  IntColumn get maxSellingPriceCentimes =>
      integer().withDefault(const Constant(0))();
  IntColumn get batteryHealth => integer().nullable()();
  TextColumn get conditionNotes => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('available'))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  IntColumn get serverVersion => integer().withDefault(const Constant(0))();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class DeviceImages extends Table {
  TextColumn get id => text()();
  TextColumn get deviceId => text().references(Devices, #id)();
  TextColumn get storagePath => text().nullable()();
  TextColumn get localPath => text().nullable()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class DeviceChecks extends Table {
  TextColumn get id => text()();
  TextColumn get deviceId => text().references(Devices, #id)();
  TextColumn get component => text()();
  TextColumn get condition => text()();
  TextColumn get verificationSource => text()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Reservations extends Table {
  TextColumn get id => text()();
  TextColumn get deviceId => text().references(Devices, #id)();
  TextColumn get customerName => text().nullable()();
  DateTimeColumn get reservedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get createdBy => text()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get deviceId => text().references(Devices, #id)();
  IntColumn get actualSellingPriceCentimes => integer().nullable()();
  DateTimeColumn get soldAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get soldBy => text()();
  TextColumn get notes => text().nullable()();
  IntColumn get version => integer().withDefault(const Constant(1))();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get deviceId => text().references(Devices, #id)();
  IntColumn get amountCentimes => integer()();
  TextColumn get description => text()();
  IntColumn get version => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ActivityLogs extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get userId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get eventType => text()();
  TextColumn get metadata => text().withDefault(const Constant('{}'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SyncOperations extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operationType => text()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  TextColumn get error => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Stores,
    StoreMembers,
    Devices,
    DeviceImages,
    DeviceChecks,
    Reservations,
    Sales,
    Expenses,
    ActivityLogs,
    SyncOperations,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2)
        await m.addColumn(syncOperations, syncOperations.nextRetryAt);
      if (from < 3) await m.addColumn(expenses, expenses.version);
      if (from < 4) await m.addColumn(devices, devices.serverVersion);
    },
  );

  static QueryExecutor _openConnection() {
    return LazyDatabase(() async {
      final directory = await getApplicationDocumentsDirectory();
      final file = File(p.join(directory.path, 'phonestock.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }
}

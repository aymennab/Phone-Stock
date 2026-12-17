import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phonestock/core/database/app_database.dart';

void main() {
  test(
    'upgrades the existing local schema without removing queued rows',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'phonestock-drift-',
      );
      final file = File('${directory.path}/phonestock.sqlite');
      final original = AppDatabase(NativeDatabase(file));
      await original
          .into(original.stores)
          .insert(StoresCompanion.insert(id: 'store-1', name: 'Test shop'));
      await original
          .into(original.syncOperations)
          .insert(
            SyncOperationsCompanion.insert(
              id: 'queued-op',
              entityType: 'device',
              entityId: 'device-1',
              operationType: 'create',
              payload: '{}',
            ),
          );

      // Recreate the two affected columns as they existed in local schema v1.
      await original.customStatement(
        'ALTER TABLE sync_operations DROP COLUMN next_retry_at',
      );
      await original.customStatement(
        'ALTER TABLE expenses DROP COLUMN version',
      );
      await original.customStatement(
        'ALTER TABLE devices DROP COLUMN server_version',
      );
      await original.customStatement('PRAGMA user_version = 1');
      await original.close();

      final upgraded = AppDatabase(NativeDatabase(file));
      final operations = await upgraded
          .customSelect('PRAGMA table_info(sync_operations)')
          .get();
      final expenses = await upgraded
          .customSelect('PRAGMA table_info(expenses)')
          .get();
      final devices = await upgraded
          .customSelect('PRAGMA table_info(devices)')
          .get();
      expect(
        operations.any((row) => row.data['name'] == 'next_retry_at'),
        isTrue,
      );
      expect(expenses.any((row) => row.data['name'] == 'version'), isTrue);
      expect(
        devices.any((row) => row.data['name'] == 'server_version'),
        isTrue,
      );
      expect(
        await upgraded.select(upgraded.syncOperations).getSingle(),
        isNotNull,
      );
      await upgraded.close();
      await directory.delete(recursive: true);
    },
  );
}

import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/network/server_api.dart';
import '../../../core/providers/app_database_provider.dart';
import '../../../core/settings/settings_repository.dart';
import '../../../core/sync/sync_engine.dart';
import '../../activity_log/presentation/activity_log_page.dart';
import '../../dashboard/presentation/dashboard_page.dart';
import '../../sales/presentation/sales_history_page.dart';
import '../../settings/presentation/backup_page.dart';
import '../../settings/presentation/settings_page.dart';
import '../../settings/presentation/sync_status_page.dart';

class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    this.database,
    this.storeId = '',
    this.userId = '',
    this.onThemeModeChanged,
    this.onLocaleChanged,
    this.api,
    this.syncEngine,
  });
  final AppDatabase? database;
  final String storeId;
  final String userId;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<String>? onLocaleChanged;
  final ServerApi? api;
  final SyncEngine? syncEngine;

  @override
  Widget build(BuildContext context) {
    final db = database ?? appDatabase;

    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.receipt_long),
            title: const Text('سجل المبيعات'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SalesHistoryPage(
                  database: db,
                  storeId: storeId,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text('التقارير المالية'),
            subtitle: const Text('متاحة من لوحة التحكم'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DashboardPage(database: db, storeId: storeId),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('سجل النشاط'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ActivityLogPage(database: db, storeId: storeId),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('حالة المزامنة'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SyncStatusPage(
                  database: db,
                  storeId: storeId,
                  engine: syncEngine,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.backup),
            title: const Text('النسخ الاحتياطي والاستعادة'),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => BackupPage(database: db))),
          ),
          ListTile(
            leading: const Icon(Icons.settings),
            title: const Text('الإعدادات'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SettingsPage(
                  settings: SettingsRepository(),
                  onThemeModeChanged: onThemeModeChanged,
                  onLocaleChanged: onLocaleChanged,
                  api: api ?? ServerApi(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

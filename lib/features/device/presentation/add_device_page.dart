import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import 'device_form_page.dart';

class AddDevicePage extends StatelessWidget {
  const AddDevicePage({
    super.key,
    required this.database,
    required this.storeId,
    required this.userId,
  });

  final AppDatabase database;
  final String storeId;
  final String userId;

  @override
  Widget build(BuildContext context) {
    return DeviceFormPage(database: database, storeId: storeId, userId: userId);
  }
}

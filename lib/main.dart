import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/network/server_api.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/store/data/store_repository.dart';

final phoneStockApi = ServerApi();
final phoneStockAuth = AuthRepository(api: phoneStockApi);
final phoneStockStores = StoreRepository(api: phoneStockApi);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await phoneStockAuth.restoreSession();
  runApp(const PhoneStockRoot());
}

class PhoneStockRoot extends StatelessWidget {
  const PhoneStockRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return PhoneStockApp(
      authRepository: phoneStockAuth,
      storeRepository: phoneStockStores,
    );
  }
}

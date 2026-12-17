import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_database_provider.dart';
import '../../device/presentation/device_details_page.dart';
import '../data/qr_service.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({
    super.key,
    this.database,
    this.storeId = '',
    this.userId = '',
  });
  final AppDatabase? database;
  final String storeId;
  final String userId;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final _controller = MobileScannerController();
  bool _handled = false;
  String? _message;

  Future<void> _handle(String payload) async {
    if (_handled) return;
    final database = widget.database ?? appDatabase;
    final code = QrService(database).decodeDevice(payload);
    if (code == null) {
      setState(() => _message = 'رمز QR غير صالح لـ PhoneStock');
      return;
    }
    final device = await QrService(
      database,
    ).findByInternalCode(code, storeId: widget.storeId);
    if (!mounted) return;
    if (device == null) {
      setState(
        () =>
            _message = 'الهاتف غير متوفر على هذا الجهاز أو لم تتم مزامنته بعد',
      );
      return;
    }
    _handled = true;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeviceDetailsPage(
          database: database,
          storeId: widget.storeId,
          userId: widget.userId,
          deviceId: device.id,
        ),
      ),
    );
    _handled = false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مسح رمز QR')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              final value = capture.barcodes.firstOrNull?.rawValue;
              if (value != null) _handle(value);
            },
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _message ?? 'وجه الكاميرا إلى رمز الهاتف',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

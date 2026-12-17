import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../../inventory/domain/device_inventory_models.dart';
import '../data/sales_repository.dart';

class SaleFormPage extends StatefulWidget {
  const SaleFormPage({
    super.key,
    required this.database,
    required this.device,
    required this.userId,
  });
  final AppDatabase database;
  final DeviceRecord device;
  final String userId;

  @override
  State<SaleFormPage> createState() => _SaleFormPageState();
}

class _SaleFormPageState extends State<SaleFormPage> {
  final _price = TextEditingController();
  final _notes = TextEditingController();
  bool _saving = false;
  String? _error;

  Future<void> _sell() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await SalesRepository(widget.database).sellDevice(
        deviceId: widget.device.id,
        userId: widget.userId,
        actualSellingPriceCentimes: Money.centsFromText(_price.text),
        notes: _notes.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تسجيل البيع')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${widget.device.brand} ${widget.device.model} • ${widget.device.internalCode}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'سعر البيع الفعلي بال سنتيم (اختياري)',
              helperText: 'اتركه فارغاً إذا لم يكن السعر معروفاً',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'ملاحظات البيع'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _sell,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('تأكيد البيع'),
          ),
        ],
      ),
    );
  }
}

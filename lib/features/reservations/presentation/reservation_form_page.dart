import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../inventory/domain/device_inventory_models.dart';
import '../data/reservation_repository.dart';

class ReservationFormPage extends StatefulWidget {
  const ReservationFormPage({
    super.key,
    required this.database,
    required this.device,
    required this.userId,
  });
  final AppDatabase database;
  final DeviceRecord device;
  final String userId;

  @override
  State<ReservationFormPage> createState() => _ReservationFormPageState();
}

class _ReservationFormPageState extends State<ReservationFormPage> {
  final _customer = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _expiresAt;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ReservationRepository(widget.database).createReservation(
        deviceId: widget.device.id,
        userId: widget.userId,
        customerName: _customer.text,
        expiresAt: _expiresAt,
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
      appBar: AppBar(title: const Text('حجز الهاتف')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: _customer,
            decoration: const InputDecoration(labelText: 'اسم العميل'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final date = await showDatePicker(
                context: context,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (date != null) setState(() => _expiresAt = date);
            },
            icon: const Icon(Icons.calendar_month),
            label: Text(
              _expiresAt == null
                  ? 'تاريخ انتهاء الحجز'
                  : _expiresAt!.toString().substring(0, 10),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _notes,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'ملاحظات الحجز'),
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
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('تأكيد الحجز'),
          ),
        ],
      ),
    );
  }
}

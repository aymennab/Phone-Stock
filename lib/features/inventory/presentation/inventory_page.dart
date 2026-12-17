import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../../device/presentation/device_details_page.dart';
import '../../device/presentation/device_form_page.dart';
import '../data/device_inventory_repository.dart';
import '../domain/device_inventory_models.dart';

class DeviceInventoryPage extends StatefulWidget {
  const DeviceInventoryPage({
    super.key,
    required this.database,
    required this.storeId,
    required this.userId,
  });
  final AppDatabase database;
  final String storeId;
  final String userId;
  @override
  State<DeviceInventoryPage> createState() => _DeviceInventoryPageState();
}

class _DeviceInventoryPageState extends State<DeviceInventoryPage> {
  late final DeviceInventoryRepository _repository;
  final _search = TextEditingController();
  List<DeviceRecord> _devices = [];
  DeviceStatus? _status;
  DeviceCategory? _category;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = DeviceInventoryRepository(widget.database);
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final devices = await _repository.listDevices(
        widget.storeId,
        DeviceFilter(query: _search.text, status: _status, category: _category),
      );
      if (!mounted) return;
      setState(() => _devices = devices);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openAdd() async {
    await Navigator.of(context).push<DeviceRecord>(
      MaterialPageRoute(
        builder: (_) => DeviceFormPage(
          database: widget.database,
          storeId: widget.storeId,
          userId: widget.userId,
        ),
      ),
    );
    await _load();
  }

  Future<void> _openDetails(DeviceRecord device) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeviceDetailsPage(
          database: widget.database,
          storeId: widget.storeId,
          userId: widget.userId,
          deviceId: device.id,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون'),
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAdd,
        tooltip: 'إضافة هاتف',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SearchBar(
              controller: _search,
              hintText: 'ابحث بالعلامة، الموديل، الكود، IMEI أو الملاحظات',
              leading: const Icon(Icons.search),
              onChanged: (_) => _load(),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                ChoiceChip(
                  label: const Text('الكل'),
                  selected: _status == null,
                  onSelected: (_) {
                    setState(() => _status = null);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('متاح'),
                  selected: _status == DeviceStatus.available,
                  onSelected: (_) {
                    setState(() => _status = DeviceStatus.available);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('محجوز'),
                  selected: _status == DeviceStatus.reserved,
                  onSelected: (_) {
                    setState(() => _status = DeviceStatus.reserved);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('مباع'),
                  selected: _status == DeviceStatus.sold,
                  onSelected: (_) {
                    setState(() => _status = DeviceStatus.sold);
                    _load();
                  },
                ),
                const SizedBox(width: 16),
                ChoiceChip(
                  label: const Text('جديد'),
                  selected: _category == DeviceCategory.newDevice,
                  onSelected: (_) {
                    setState(() => _category = DeviceCategory.newDevice);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('مستعمل'),
                  selected: _category == DeviceCategory.used,
                  onSelected: (_) {
                    setState(() => _category = DeviceCategory.used);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('مجدد'),
                  selected: _category == DeviceCategory.refurbished,
                  onSelected: (_) {
                    setState(() => _category = DeviceCategory.refurbished);
                    _load();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : _devices.isEmpty
                ? const Center(child: Text('لا توجد سجلات مطابقة'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _devices.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, index) => _DeviceTile(
                        device: _devices[index],
                        onTap: () => _openDetails(_devices[index]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.onTap});
  final DeviceRecord device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          child: Text(device.internalCode.replaceFirst('PH-', '')),
        ),
        title: Text('${device.brand} ${device.model}'),
        subtitle: Text(
          '${device.storage} • ${_statusLabel(device.status)}\n${device.internalCode}',
        ),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Money.formatCentimes(device.minSellingPriceCentimes),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text('الحد الأدنى', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'reserved':
        return 'محجوز';
      case 'sold':
        return 'مباع';
      default:
        return 'متاح';
    }
  }
}

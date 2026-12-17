import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../data/sales_repository.dart';

class SalesHistoryPage extends StatefulWidget {
  const SalesHistoryPage({
    super.key,
    required this.database,
    this.storeId,
  });
  final AppDatabase database;
  final String? storeId;

  @override
  State<SalesHistoryPage> createState() => _SalesHistoryPageState();
}

class _SalesHistoryPageState extends State<SalesHistoryPage> {
  late final SalesRepository _repository;
  var _sales = <dynamic>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _repository = SalesRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    var sales = await _repository.listSales();
    final storeId = widget.storeId;
    if (storeId != null && storeId.isNotEmpty) {
      final devices = await (widget.database.select(
        widget.database.devices,
      )..where((device) => device.storeId.equals(storeId))).get();
      final deviceIds = devices.map((device) => device.id).toSet();
      sales = sales.where((sale) => deviceIds.contains(sale.deviceId)).toList();
    }
    if (!mounted) return;
    setState(() {
      _sales = sales;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل المبيعات')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _sales.isEmpty
          ? const Center(child: Text('لا توجد مبيعات مسجلة'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _sales.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, index) {
                final sale = _sales[index];
                return Card(
                  child: ListTile(
                    title: Text(
                      sale.actualSellingPriceCentimes == null
                          ? 'سعر البيع غير متوفر'
                          : Money.formatCentimes(
                              sale.actualSellingPriceCentimes,
                            ),
                    ),
                    subtitle: Text(
                      '${sale.soldAt} • ${switch (sale.syncStatus) {
                        'confirmed' => 'مؤكد من الخادم',
                        'conflict' => 'متعارض ويحتاج مراجعة',
                        'pending' => 'بيع محلي بانتظار المزامنة',
                        _ => 'سجل محلي غير مؤكد',
                      }}',
                    ),
                    trailing: const Icon(Icons.receipt_long),
                  ),
                );
              },
            ),
    );
  }
}

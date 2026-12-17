import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../data/activity_repository.dart';

class ActivityLogPage extends StatefulWidget {
  const ActivityLogPage({
    super.key,
    required this.database,
    required this.storeId,
  });
  final AppDatabase database;
  final String storeId;

  @override
  State<ActivityLogPage> createState() => _ActivityLogPageState();
}

class _ActivityLogPageState extends State<ActivityLogPage> {
  late final ActivityRepository _repository;
  List<ActivityItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _repository = ActivityRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    final items = await _repository.list(widget.storeId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل النشاط')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? const Center(child: Text('لا توجد أحداث مسجلة'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, index) {
                final item = _items[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(_eventLabel(item.eventType)),
                    subtitle: Text('${item.userId}\n${item.createdAt}'),
                    isThreeLine: true,
                  ),
                );
              },
            ),
    );
  }

  String _eventLabel(String event) {
    const labels = {
      'device_created': 'تم إضافة هاتف',
      'device_updated': 'تم تعديل هاتف',
      'device_status_changed': 'تم تغيير حالة هاتف',
      'device_reserved': 'تم حجز هاتف',
      'reservation_updated': 'تم تعديل حجز',
      'reservation_cancelled': 'تم إلغاء حجز',
      'device_sold': 'تم بيع هاتف',
      'sale_corrected': 'تم تصحيح بيع',
      'device_archived': 'تم أرشفة هاتف',
    };
    return labels[event] ?? event;
  }
}

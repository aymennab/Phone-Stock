import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../../activity_log/data/activity_repository.dart';
import '../../reports/data/report_repository.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.database,
    required this.storeId,
  });
  final AppDatabase database;
  final String storeId;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final ReportRepository _reports;
  late final ActivityRepository _activities;
  PhoneStockReport? _report;
  List<ActivityItem> _activity = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reports = ReportRepository(widget.database);
    _activities = ActivityRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final report = await _reports.loadReport(widget.storeId);
    final activity = await _activities.list(widget.storeId, limit: 8);
    if (!mounted) return;
    setState(() {
      _report = report;
      _activity = activity;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final report = _report!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('لوحة التحكم'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _StatCard(
                  title: 'متاح',
                  value: report.available.toString(),
                  color: Colors.green,
                ),
                _StatCard(
                  title: 'محجوز',
                  value: report.reserved.toString(),
                  color: Colors.orange,
                ),
                _StatCard(
                  title: 'مباع',
                  value: report.sold.toString(),
                  color: Colors.blue,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'قيمة المخزون',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'تكلفة المخزون النشط: ${Money.formatCentimes(report.activePurchaseCost)}',
                    ),
                    Text(
                      'القيمة بالحد الأدنى: ${Money.formatCentimes(report.expectedMinimumValue)}',
                    ),
                    Text(
                      'القيمة بالحد الأعلى: ${Money.formatCentimes(report.expectedMaximumValue)}',
                    ),
                    Text(
                      'الهامش المتوقع الأدنى: ${Money.formatCentimes(report.expectedMinimumMargin)}',
                    ),
                    Text(
                      'الهامش المتوقع الأعلى: ${Money.formatCentimes(report.expectedMaximumMargin)}',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'المبيعات والأرباح المحققة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'مبيعات اليوم: ${Money.formatCentimes(report.todaySalesCentimes)}',
                    ),
                    Text(
                      'مبيعات الشهر: ${Money.formatCentimes(report.monthSalesCentimes)}',
                    ),
                    Text(
                      'ربح اليوم: ${Money.formatCentimes(report.todayProfitCentimes)}',
                    ),
                    Text(
                      'ربح الشهر: ${Money.formatCentimes(report.monthProfitCentimes)}',
                    ),
                    if (report.unknownProfitCount > 0)
                      Text(
                        'مبيعات بسعر غير متوفر: ${report.unknownProfitCount}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'النشاط الأخير',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (_activity.isEmpty) const Text('لا توجد أحداث'),
                    for (final item in _activity)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.history),
                        title: Text(item.eventType),
                        subtitle: Text(item.createdAt.toString()),
                        contentPadding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.color,
  });
  final String title;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 105,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(
                value,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(color: color),
              ),
              const SizedBox(height: 4),
              Text(title),
            ],
          ),
        ),
      ),
    );
  }
}

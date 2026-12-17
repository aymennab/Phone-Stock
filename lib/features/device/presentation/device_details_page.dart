import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../../inventory/data/device_inventory_repository.dart';
import '../../inventory/domain/device_inventory_models.dart';
import '../../expenses/data/expense_repository.dart';
import '../../qr/data/qr_service.dart';
import '../../reservations/presentation/reservation_form_page.dart';
import '../../sales/presentation/sale_form_page.dart';
import 'device_form_page.dart';

class DeviceDetailsPage extends StatefulWidget {
  const DeviceDetailsPage({
    super.key,
    required this.database,
    required this.storeId,
    required this.userId,
    required this.deviceId,
  });

  final AppDatabase database;
  final String storeId;
  final String userId;
  final String deviceId;

  @override
  State<DeviceDetailsPage> createState() => _DeviceDetailsPageState();
}

class _DeviceDetailsPageState extends State<DeviceDetailsPage> {
  late final DeviceInventoryRepository _repository;
  DeviceRecord? _device;
  List<DeviceInspection> _inspections = [];
  List<DeviceImageRecord> _images = [];
  List<Expense> _expenses = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = DeviceInventoryRepository(widget.database);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final device = await _repository.getDevice(widget.deviceId);
      final inspections = await _repository.getInspections(widget.deviceId);
      final images = await _repository.getImages(widget.deviceId);
      final expenses = await ExpenseRepository(widget.database)
          .listForDevice(widget.deviceId);
      if (!mounted) return;
      setState(() {
        _device = device;
        _inspections = inspections;
        _images = images;
        _expenses = expenses;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit() async {
    if (_device == null) return;
    final changed = await Navigator.of(context).push<DeviceRecord>(
      MaterialPageRoute(
        builder: (_) => DeviceFormPage(
          database: widget.database,
          storeId: widget.storeId,
          userId: widget.userId,
          device: _device,
        ),
      ),
    );
    if (changed != null) await _load();
  }

  Future<void> _editExpense([Expense? expense]) async {
    final amount = TextEditingController(
      text: expense?.amountCentimes.toString() ?? '',
    );
    final description = TextEditingController(text: expense?.description ?? '');
    final value = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(expense == null ? 'إضافة مصروف' : 'تعديل مصروف'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'المبلغ بالسنتيم'),
            ),
            TextField(
              controller: description,
              decoration: const InputDecoration(labelText: 'الوصف'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final centimes = int.tryParse(amount.text.trim());
              if (centimes == null ||
                  centimes <= 0 ||
                  description.text.trim().isEmpty) {
                return;
              }
              Navigator.pop(dialogContext, {
                'amount': centimes,
                'description': description.text.trim(),
              });
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    amount.dispose();
    description.dispose();
    if (value == null || !mounted) return;
    try {
      final repository = ExpenseRepository(widget.database);
      if (expense == null) {
        await repository.add(
          deviceId: widget.deviceId,
          userId: widget.userId,
          amountCentimes: value['amount'] as int,
          description: value['description'] as String,
        );
      } else {
        await repository.update(
          expenseId: expense.id,
          userId: widget.userId,
          amountCentimes: value['amount'] as int,
          description: value['description'] as String,
        );
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_device == null) {
      return const Scaffold(
        body: Center(child: Text('لم يتم العثور على الهاتف')),
      );
    }

    final device = _device!;
    final totalCost = device.totalCostCentimes;
    return Scaffold(
      appBar: AppBar(
        title: Text(device.internalCode),
        actions: [
          if (device.status != 'sold')
            IconButton(
              onPressed: _edit,
              tooltip: 'تعديل',
              icon: const Icon(Icons.edit),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_images.isNotEmpty)
            SizedBox(
              height: 220,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final path = _images[index].localPath;
                  return path.isEmpty
                      ? const SizedBox(width: 220)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(path),
                            width: 220,
                            height: 220,
                            fit: BoxFit.cover,
                          ),
                        );
                },
              ),
            ),
          const SizedBox(height: 16),
          Text(
            '${device.brand} ${device.model}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            '${device.storage}${device.ram == null ? '' : ' • ${device.ram} RAM'}',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text(_statusLabel(device.status))),
              Chip(label: Text(_categoryLabel(device.category))),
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
                    'المعلومات المالية',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'سعر الشراء: ${Money.formatCentimes(device.purchasePriceCentimes)}',
                  ),
                  Text(
                    'المصاريف الإضافية: ${Money.formatCentimes(device.additionalExpensesCentimes)}',
                  ),
                  Text('إجمالي التكلفة: ${Money.formatCentimes(totalCost)}'),
                  Text(
                    'الحد الأدنى: ${Money.formatCentimes(device.minSellingPriceCentimes)}',
                  ),
                  Text(
                    'الحد الأعلى: ${Money.formatCentimes(device.maxSellingPriceCentimes)}',
                  ),
                  Text(
                    'الهامش المتوقع الأدنى: ${Money.formatCentimes(device.expectedMinimumMarginCentimes)}',
                  ),
                  Text(
                    'الهامش المتوقع الأعلى: ${Money.formatCentimes(device.expectedMaximumMarginCentimes)}',
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      const Expanded(child: Text('تفصيل المصاريف')),
                      IconButton(
                        onPressed: () => _editExpense(),
                        tooltip: 'إضافة مصروف',
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  if (_expenses.isEmpty) const Text('لا توجد مصاريف مفصلة'),
                  for (final expense in _expenses)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(expense.description),
                      subtitle: Text(
                        Money.formatCentimes(expense.amountCentimes),
                      ),
                      trailing: IconButton(
                        onPressed: () => _editExpense(expense),
                        tooltip: 'تعديل المصروف',
                        icon: const Icon(Icons.edit_outlined),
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
                    'المعلومات والفحص',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'صحة البطارية: ${device.batteryHealth == null ? 'غير متاحة' : '${device.batteryHealth}%'}',
                  ),
                  if (device.color != null) Text('اللون: ${device.color}'),
                  if (device.imei != null) Text('IMEI: ${device.imei}'),
                  if (device.serialNumber != null)
                    Text('الرقم التسلسلي: ${device.serialNumber}'),
                  if (device.purchaseDate != null)
                    Text('تاريخ الشراء: ${device.purchaseDate}'),
                  if (device.conditionNotes?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    Text(device.conditionNotes!),
                  ],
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
                    'قائمة الفحص',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (_inspections.isEmpty)
                    const Text('لا توجد عناصر فحص مسجلة'),
                  for (final inspection in _inspections)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${inspection.component}: ${inspection.condition}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            inspection.verificationSource == 'verified'
                                ? 'تم التحقق'
                                : 'معلومة من البائع',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (inspection.notes?.isNotEmpty == true)
                            Text(inspection.notes!),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    'رمز QR',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  QrImageView(
                    data: QrService(widget.database)
                        .encodeDevice(device.internalCode),
                    size: 180,
                  ),
                  const SizedBox(height: 8),
                  Text(device.internalCode),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              if (device.status == 'available')
                FilledButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ReservationFormPage(
                          database: widget.database,
                          device: device,
                          userId: widget.userId,
                        ),
                      ),
                    );
                    await _load();
                  },
                  icon: const Icon(Icons.bookmark_add),
                  label: const Text('حجز'),
                ),
              if (device.status != 'sold')
                FilledButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SaleFormPage(
                          database: widget.database,
                          device: device,
                          userId: widget.userId,
                        ),
                      ),
                    );
                    await _load();
                  },
                  icon: const Icon(Icons.sell),
                  label: const Text('تسجيل البيع'),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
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

  String _categoryLabel(String category) {
    switch (category) {
      case 'new':
        return 'جديد';
      case 'refurbished':
        return 'مجدد';
      default:
        return 'مستعمل';
    }
  }
}

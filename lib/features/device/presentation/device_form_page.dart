import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utilities/money.dart';
import '../../inventory/data/device_inventory_repository.dart';
import '../../inventory/domain/device_inventory_models.dart';

class DeviceFormPage extends StatefulWidget {
  const DeviceFormPage({
    super.key,
    required this.database,
    required this.storeId,
    required this.userId,
    this.device,
  });

  final AppDatabase database;
  final String storeId;
  final String userId;
  final DeviceRecord? device;

  @override
  State<DeviceFormPage> createState() => _DeviceFormPageState();
}

class _DeviceFormPageState extends State<DeviceFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final DeviceInventoryRepository _repository;
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _storage = TextEditingController();
  final _ram = TextEditingController();
  final _color = TextEditingController();
  final _imei = TextEditingController();
  final _serial = TextEditingController();
  final _purchasePrice = TextEditingController();
  final _additionalExpenses = TextEditingController();
  final _minimumPrice = TextEditingController();
  final _maximumPrice = TextEditingController();
  final _batteryHealth = TextEditingController();
  final _notes = TextEditingController();
  final _purchaseDate = TextEditingController();

  String _category = 'used';
  bool _saving = false;
  String? _error;
  final List<String> _imagePaths = [];
  final Map<String, _InspectionValue> _inspections = {};

  static const _components = <String>[
    'الشاشة',
    'البطارية',
    'الكاميرا الأمامية',
    'الكاميرات الخلفية',
    'Face ID',
    'البصمة',
    'منفذ الشحن',
    'السماعات',
    'الميكروفون',
    'الشبكة',
    'Wi-Fi',
    'Bluetooth',
    'الأزرار',
    'الحساسات',
  ];

  @override
  void initState() {
    super.initState();
    _repository = DeviceInventoryRepository(widget.database);
    for (final component in _components) {
      _inspections[component] = const _InspectionValue(
        condition: 'غير معروف',
        verificationSource: 'seller',
      );
    }
    final device = widget.device;
    if (device != null) {
      _brand.text = device.brand;
      _model.text = device.model;
      _storage.text = device.storage;
      _ram.text = device.ram ?? '';
      _color.text = device.color ?? '';
      _imei.text = device.imei ?? '';
      _serial.text = device.serialNumber ?? '';
      _purchasePrice.text = device.purchasePriceCentimes.toString();
      _additionalExpenses.text = device.additionalExpensesCentimes.toString();
      _minimumPrice.text = device.minSellingPriceCentimes.toString();
      _maximumPrice.text = device.maxSellingPriceCentimes.toString();
      _batteryHealth.text = device.batteryHealth?.toString() ?? '';
      _notes.text = device.conditionNotes ?? '';
      _purchaseDate.text = device.purchaseDate ?? '';
      _category = device.category;
      _loadExisting();
    }
  }

  Future<void> _loadExisting() async {
    if (widget.device == null) return;
    final inspections = await _repository.getInspections(widget.device!.id);
    final images = await _repository.getImages(widget.device!.id);
    if (!mounted) return;
    setState(() {
      for (final inspection in inspections) {
        _inspections[inspection.component] = _InspectionValue(
          condition: inspection.condition,
          verificationSource: inspection.verificationSource,
          notes: inspection.notes,
        );
      }
      _imagePaths
        ..clear()
        ..addAll(images.map((image) => image.localPath));
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _brand,
      _model,
      _storage,
      _ram,
      _color,
      _imei,
      _serial,
      _purchasePrice,
      _additionalExpenses,
      _minimumPrice,
      _maximumPrice,
      _batteryHealth,
      _notes,
      _purchaseDate,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final XFile? selected;
    if (source == ImageSource.gallery) {
      selected = await picker.pickImage(source: source, imageQuality: 82);
    } else {
      selected = await picker.pickImage(source: source, imageQuality: 82);
    }
    if (selected == null) return;

    final directory = await getApplicationDocumentsDirectory();
    final deviceDirectory = Directory(p.join(directory.path, 'device_images'));
    await deviceDirectory.create(recursive: true);
    final target = p.join(
      deviceDirectory.path,
      '${const Uuid().v4()}${p.extension(selected.path)}',
    );
    await File(selected.path).copy(target);
    if (mounted) setState(() => _imagePaths.add(target));
  }

  int _money(TextEditingController controller) {
    return Money.centsFromText(controller.text) ?? 0;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final battery = int.tryParse(_batteryHealth.text.trim());
    if (battery != null && (battery < 0 || battery > 100)) {
      setState(() => _error = 'صحة البطارية يجب أن تكون بين 0 و 100');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final inspections = _inspections.entries
        .map(
          (entry) => DeviceInspection(
            component: entry.key,
            condition: entry.value.condition,
            verificationSource: entry.value.verificationSource,
            notes: entry.value.notes,
          ),
        )
        .toList();

    try {
      DeviceRecord record;
      if (widget.device == null) {
        record = await _repository.createDevice(
          storeId: widget.storeId,
          createdBy: widget.userId,
          brand: _brand.text,
          model: _model.text,
          storage: _storage.text,
          ram: _ram.text,
          color: _color.text,
          category: _category,
          imei: _imei.text,
          serialNumber: _serial.text,
          purchaseDate: _purchaseDate.text,
          purchasePriceCentimes: _money(_purchasePrice),
          additionalExpensesCentimes: _money(_additionalExpenses),
          minSellingPriceCentimes: _money(_minimumPrice),
          maxSellingPriceCentimes: _money(_maximumPrice),
          batteryHealth: battery,
          conditionNotes: _notes.text,
          inspections: inspections,
        );
      } else {
        record = await _repository.updateDevice(
          id: widget.device!.id,
          userId: widget.userId,
          brand: _brand.text,
          model: _model.text,
          storage: _storage.text,
          ram: _ram.text,
          color: _color.text,
          category: _category,
          imei: _imei.text,
          serialNumber: _serial.text,
          purchaseDate: _purchaseDate.text,
          purchasePriceCentimes: _money(_purchasePrice),
          additionalExpensesCentimes: _money(_additionalExpenses),
          minSellingPriceCentimes: _money(_minimumPrice),
          maxSellingPriceCentimes: _money(_maximumPrice),
          batteryHealth: battery,
          conditionNotes: _notes.text,
          inspections: inspections,
        );
      }
      await _repository.setImages(record.id, _imagePaths);
      if (mounted) Navigator.of(context).pop(record);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.device != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'تعديل الهاتف' : 'إضافة هاتف')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'المعلومات الأساسية',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _brand,
              decoration: const InputDecoration(labelText: 'العلامة'),
              validator: (v) => v == null || v.trim().isEmpty ? 'مطلوب' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _model,
              decoration: const InputDecoration(labelText: 'الموديل'),
              validator: (v) => v == null || v.trim().isEmpty ? 'مطلوب' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _storage,
              decoration: const InputDecoration(labelText: 'السعة'),
              validator: (v) => v == null || v.trim().isEmpty ? 'مطلوب' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _ram,
                    decoration: const InputDecoration(labelText: 'RAM'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _color,
                    decoration: const InputDecoration(labelText: 'اللون'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'الفئة'),
              items: const [
                DropdownMenuItem(value: 'new', child: Text('جديد')),
                DropdownMenuItem(value: 'used', child: Text('مستعمل')),
                DropdownMenuItem(value: 'refurbished', child: Text('مجدد')),
              ],
              onChanged: (value) => setState(() => _category = value ?? 'used'),
            ),
            const SizedBox(height: 16),
            Text(
              'المعلومات الحساسة',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _imei,
              decoration: const InputDecoration(labelText: 'IMEI'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _serial,
              decoration: const InputDecoration(labelText: 'الرقم التسلسلي'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _purchaseDate,
              decoration: const InputDecoration(
                labelText: 'تاريخ الشراء YYYY-MM-DD',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'المعلومات المالية — سنتيم',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _purchasePrice,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'سعر الشراء بال سنتيم',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _additionalExpenses,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'مصاريف إضافية بال سنتيم',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _minimumPrice,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'الحد الأدنى للبيع بال سنتيم',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _maximumPrice,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'الحد الأعلى للبيع بال سنتيم',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'الحالة والفحص',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _batteryHealth,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'صحة البطارية 0-100',
              ),
            ),
            const SizedBox(height: 12),
            for (final component in _components)
              _InspectionEditor(
                component: component,
                value: _inspections[component]!,
                onChanged: (value) =>
                    setState(() => _inspections[component] = value),
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'ملاحظات وعيوب وخلوات',
              ),
            ),
            const SizedBox(height: 16),
            Text('الصور', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _imagePaths.length; i++)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(_imagePaths[i]),
                          width: 100,
                          height: 100,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: IconButton(
                          onPressed: () =>
                              setState(() => _imagePaths.removeAt(i)),
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ),
                      if (i == 0)
                        Positioned(
                          bottom: 4,
                          right: 4,
                          child: Container(
                            color: Colors.black54,
                            padding: const EdgeInsets.all(4),
                            child: const Text(
                              'أساسية',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('كاميرا'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('معرض'),
                  ),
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
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(editing ? 'حفظ التعديلات' : 'إضافة الهاتف'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InspectionValue {
  const _InspectionValue({
    required this.condition,
    required this.verificationSource,
    this.notes,
  });
  final String condition;
  final String verificationSource;
  final String? notes;
}

class _InspectionEditor extends StatelessWidget {
  const _InspectionEditor({
    required this.component,
    required this.value,
    required this.onChanged,
  });
  final String component;
  final _InspectionValue value;
  final ValueChanged<_InspectionValue> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(component, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: value.condition,
              items: const [
                DropdownMenuItem(value: 'يعمل', child: Text('يعمل')),
                DropdownMenuItem(value: 'لا يعمل', child: Text('لا يعمل')),
                DropdownMenuItem(
                  value: 'تم الاستبدال',
                  child: Text('تم الاستبدال'),
                ),
                DropdownMenuItem(value: 'أصلي', child: Text('أصلي')),
                DropdownMenuItem(
                  value: 'استبدال أصلي',
                  child: Text('استبدال أصلي'),
                ),
                DropdownMenuItem(
                  value: 'استبدال غير أصلي',
                  child: Text('استبدال غير أصلي'),
                ),
                DropdownMenuItem(value: 'غير معروف', child: Text('غير معروف')),
                DropdownMenuItem(
                  value: 'غير قابل للتطبيق',
                  child: Text('غير قابل للتطبيق'),
                ),
              ],
              onChanged: (condition) => onChanged(
                _InspectionValue(
                  condition: condition ?? value.condition,
                  verificationSource: value.verificationSource,
                  notes: value.notes,
                ),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: value.verificationSource,
              items: const [
                DropdownMenuItem(value: 'verified', child: Text('تم التحقق')),
                DropdownMenuItem(
                  value: 'seller',
                  child: Text('معلومة من البائع'),
                ),
              ],
              onChanged: (source) => onChanged(
                _InspectionValue(
                  condition: value.condition,
                  verificationSource: source ?? value.verificationSource,
                  notes: value.notes,
                ),
              ),
            ),
            TextFormField(
              initialValue: value.notes,
              decoration: const InputDecoration(labelText: 'ملاحظات العنصر'),
              onChanged: (notes) => onChanged(
                _InspectionValue(
                  condition: value.condition,
                  verificationSource: value.verificationSource,
                  notes: notes,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

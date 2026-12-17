import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/backup/backup_service.dart';
import '../../../core/database/app_database.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.database});
  final AppDatabase database;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _backup = BackupService();
  List<File> _files = [];
  String? _message;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final files = await _backup.listBackups();
    if (!mounted) return;
    setState(() => _files = files);
  }

  Future<void> _create() async {
    try {
      final file = await _backup.createBackup();
      setState(
        () => _message = 'تم إنشاء النسخة: ${file.path.split('/').last}',
      );
      await _refresh();
    } catch (error) {
      setState(() => _message = error.toString());
    }
  }

  Future<void> _restore(File file) async {
    final confirm =
        await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('استعادة النسخة؟'),
            content: const Text(
              'سيتم استبدال قاعدة البيانات المحلية الحالية بعد التحقق من النسخة.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('استعادة'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirm) return;
    try {
      await _backup.restoreBackup(file, database: widget.database);
      setState(() => _message = 'تم استعادة النسخة بنجاح. أعد تشغيل التطبيق.');
    } catch (error) {
      setState(() => _message = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: _create,
            icon: const Icon(Icons.backup),
            label: const Text('إنشاء نسخة احتياطية'),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_message!, textAlign: TextAlign.center),
            ),
          const SizedBox(height: 16),
          Text(
            'النسخ المحفوظة',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_files.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('لا توجد نسخ محفوظة'),
            ),
          for (final file in _files)
            Card(
              child: ListTile(
                title: Text(file.path.split('/').last),
                trailing: TextButton(
                  onPressed: () => _restore(file),
                  child: const Text('استعادة'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

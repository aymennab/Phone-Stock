import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/sync/sync_engine.dart';

class SyncStatusPage extends StatefulWidget {
  const SyncStatusPage({
    super.key,
    required this.database,
    required this.storeId,
    this.engine,
  });
  final AppDatabase database;
  final String storeId;
  final SyncEngine? engine;

  @override
  State<SyncStatusPage> createState() => _SyncStatusPageState();
}

class _SyncStatusPageState extends State<SyncStatusPage> {
  late final SyncEngine _engine;
  SyncSummary? _summary;
  List<SyncOperation> _operations = [];
  List<SyncOperation> _conflicts = [];
  bool _loading = false;
  late final bool _ownsEngine;

  @override
  void initState() {
    super.initState();
    _ownsEngine = widget.engine == null;
    _engine = widget.engine ?? SyncEngine(widget.database, storeId: widget.storeId);
    if (_ownsEngine) _engine.start();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final operations = await _engine.pendingOperations();
    final conflicts = await _engine.openConflicts();
    if (!mounted) return;
    setState(() {
      _operations = operations;
      _conflicts = conflicts;
      _loading = false;
    });
  }

  Future<void> _sync() async {
    setState(() => _loading = true);
    final summary = await _engine.synchronize();
    if (!mounted) return;
    setState(() => _summary = summary);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حالة المزامنة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('عمليات المزامنة'),
              subtitle: Text(
                '${_operations.length} عملية معلقة أو تحتاج معالجة',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.warning_amber),
              title: const Text('التعارضات'),
              subtitle: Text('${_conflicts.length} تعارض مفتوح'),
            ),
          ),
          if (_summary != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _summary!.serverAvailable
                      ? 'رفع ${_summary!.uploaded} • تنزيل ${_summary!.downloaded} • تعارضات ${_summary!.conflicts} • أخطاء ${_summary!.failed}'
                      : 'الخادم غير متاح. العمليات محفوظة على هذا الهاتف.',
                ),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _sync,
            icon: const Icon(Icons.sync),
            label: const Text('مزامنة الآن'),
          ),
          if (_conflicts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'التعارضات المفتوحة',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final conflict in _conflicts)
              Card(
                child: ListTile(
                  title: Text(conflict.entityId),
                  subtitle: Text(
                    conflict.error ?? 'تعارض مزامنة',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Wrap(
                    children: [
                      TextButton(
                        onPressed: () async {
                          await _engine.resolveConflict(
                            conflictId: conflict.id,
                            resolution: 'keep-server',
                          );
                          await _refresh();
                        },
                        child: const Text('استخدام نسخة الخادم'),
                      ),
                      if ((conflict.entityType == 'device' &&
                              (conflict.operationType == 'update' ||
                                  conflict.operationType == 'archive')) ||
                          (conflict.entityType == 'expense' &&
                              conflict.operationType == 'update'))
                        TextButton(
                          onPressed: () async {
                            await _engine.resolveConflict(
                              conflictId: conflict.id,
                              resolution: 'keep-local',
                            );
                            await _refresh();
                          },
                          child: const Text('تطبيق التعديل المحلي'),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (_ownsEngine) _engine.close();
    super.dispose();
  }
}

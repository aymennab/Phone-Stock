import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../auth/data/auth_repository.dart';
import '../data/store_repository.dart';
import '../domain/store_models.dart';
import '../domain/store_validators.dart';

class StoreGatePage extends StatefulWidget {
  const StoreGatePage({
    super.key,
    required this.storeRepository,
    required this.authRepository,
    required this.onReady,
  });

  final StoreRepository storeRepository;
  final AuthRepository authRepository;
  final FutureOr<void> Function(StoreMembership) onReady;

  @override
  State<StoreGatePage> createState() => _StoreGatePageState();
}

class _StoreGatePageState extends State<StoreGatePage> {
  final _storeName = TextEditingController();
  final _invitation = TextEditingController();
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMemberships();
  }

  @override
  void dispose() {
    _storeName.dispose();
    _invitation.dispose();
    super.dispose();
  }

  Future<void> _loadMemberships() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final memberships = await widget.storeRepository.memberships();
      if (memberships.isNotEmpty) {
        await widget.onReady(memberships.first);
        return;
      }
    } catch (error) {
      _error = 'تعذر تحميل المتاجر: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createStore() async {
    if (_storeName.text.trim().isEmpty) return;
    if (StoreValidators.storeName(_storeName.text) != null) {
      setState(() => _error = StoreValidators.storeName(_storeName.text));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.storeRepository.createStore(_storeName.text);
      await _loadMemberships();
    } catch (error) {
      setState(() => _error = 'تعذر إنشاء المتجر: $error');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _acceptInvitation() async {
    if (_invitation.text.trim().isEmpty) return;
    if (StoreValidators.invitationToken(_invitation.text) != null) {
      setState(
        () => _error = StoreValidators.invitationToken(_invitation.text),
      );
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.storeRepository.acceptInvitation(_invitation.text);
      await _loadMemberships();
    } catch (error) {
      setState(() => _error = 'تعذر قبول الدعوة: $error');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('إعداد المتجر'),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: () => widget.authRepository.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                TextField(
                  controller: _storeName,
                  decoration: const InputDecoration(labelText: 'اسم المتجر'),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _submitting ? null : _createStore,
                  child: const Text('إنشاء متجر'),
                ),
                const Divider(height: 40),
                TextField(
                  controller: _invitation,
                  decoration: const InputDecoration(labelText: 'رمز الدعوة'),
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _submitting ? null : _acceptInvitation,
                  child: const Text('قبول دعوة'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

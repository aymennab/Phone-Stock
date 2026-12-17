import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

import 'core/theme/app_theme.dart';
import 'core/database/app_database.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/auth/presentation/auth_page.dart';
import 'features/dashboard/presentation/dashboard_page.dart';
import 'features/inventory/presentation/device_inventory_live_page.dart'
    as inventory_ui;
import 'features/device/presentation/add_device_page.dart';
import 'features/qr/presentation/scanner_page.dart';
import 'features/more/presentation/more_page.dart';
import 'features/store/data/store_repository.dart';
import 'features/store/domain/store_models.dart';
import 'features/store/presentation/store_gate_page.dart';
import 'core/providers/app_database_provider.dart';
import 'core/settings/settings_repository.dart';
import 'core/sync/sync_engine.dart';

class PhoneStockApp extends StatefulWidget {
  const PhoneStockApp({
    super.key,
    required this.authRepository,
    required this.storeRepository,
  });

  final AuthRepository authRepository;
  final StoreRepository storeRepository;

  @override
  State<PhoneStockApp> createState() => _PhoneStockAppState();
}

class _PhoneStockAppState extends State<PhoneStockApp> {
  ThemeMode _themeMode = ThemeMode.system;
  int _index = 0;
  StoreMembership? _selectedStore;
  String? _selectedStoreUserId;
  SyncEngine? _syncEngine;
  String? _syncStoreId;
  String? _syncUserId;
  Locale _locale = const Locale('ar');

  @override
  void initState() {
    super.initState();
    widget.authRepository.identity.addListener(_handleIdentityChange);
    _loadPreferences();
  }

  void _handleIdentityChange() {
    final userId = widget.authRepository.currentUser?.id;
    if (userId == _syncUserId) return;
    final previous = _syncEngine;
    _syncEngine = null;
    _syncStoreId = null;
    _syncUserId = null;
    if (previous != null) unawaited(previous.close());
    if (userId == null && mounted) {
      setState(() {
        _selectedStore = null;
        _selectedStoreUserId = null;
      });
    }
  }

  Future<void> _loadPreferences() async {
    final settings = SettingsRepository();
    final theme = await settings.getThemeMode();
    final locale = await settings.getLocale();
    if (!mounted) return;
    setState(() {
      _themeMode = theme == 'light'
          ? ThemeMode.light
          : theme == 'dark'
          ? ThemeMode.dark
          : ThemeMode.system;
      _locale = Locale(locale);
    });
  }

  List<Widget> get _pages {
    final userId = widget.authRepository.currentUser?.id ?? '';
    final storeId = _selectedStoreUserId == userId
        ? _selectedStore?.storeId ?? ''
        : '';
    return [
      DashboardPage(database: appDatabase, storeId: storeId),
      inventory_ui.LiveDeviceInventoryPage(
        database: appDatabase,
        storeId: storeId,
        userId: userId,
      ),
      AddDevicePage(database: appDatabase, storeId: storeId, userId: userId),
      ScannerPage(storeId: storeId, userId: userId),
      MorePage(
        storeId: storeId,
        userId: userId,
        onThemeModeChanged: _setThemeMode,
        onLocaleChanged: _setLocale,
        api: widget.authRepository.api,
        syncEngine: _syncEngine,
      ),
    ];
  }

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
  }

  void _setLocale(String languageCode) {
    setState(() => _locale = Locale(languageCode));
  }

  Future<void> _onStoreReady(StoreMembership membership, String userId) async {
    await appDatabase
        .into(appDatabase.stores)
        .insertOnConflictUpdate(
          StoresCompanion.insert(
            id: membership.storeId,
            name: membership.storeName,
          ),
        );
    await appDatabase
        .into(appDatabase.storeMembers)
        .insertOnConflictUpdate(
          StoreMembersCompanion.insert(
            id: '${membership.storeId}:$userId',
            storeId: membership.storeId,
            userId: userId,
            role: Value(membership.role),
          ),
        );
    if (_syncStoreId != membership.storeId || _syncUserId != userId) {
      final previous = _syncEngine;
      _syncEngine = SyncEngine(appDatabase, storeId: membership.storeId);
      _syncStoreId = membership.storeId;
      _syncUserId = userId;
      if (previous != null) await previous.close();
      _syncEngine!.start();
    }
    if (!mounted) return;
    setState(() {
      _selectedStore = membership;
      _selectedStoreUserId = userId;
    });
  }

  @override
  void dispose() {
    widget.authRepository.identity.removeListener(_handleIdentityChange);
    final engine = _syncEngine;
    if (engine != null) unawaited(engine.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PhoneStock',
      debugShowCheckedModeBanner: false,
      locale: _locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => Directionality(
        textDirection: _locale.languageCode == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child ?? const SizedBox.shrink(),
      ),
      themeMode: _themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: ValueListenableBuilder<AuthIdentity?>(
        valueListenable: widget.authRepository.identity,
        builder: (context, identity, _) {
          if (identity == null) {
            return AuthPage(repository: widget.authRepository);
          }
          final store = _selectedStoreUserId == identity.id
              ? _selectedStore
              : null;
          return _AuthGate(
            selectedStore: store,
            storeRepository: widget.storeRepository,
            authRepository: widget.authRepository,
            onStoreReady: (membership) =>
                _onStoreReady(membership, identity.id),
            child: _MainShell(
              index: _index,
              pages: _pages,
              onDestinationSelected: (value) => setState(() => _index = value),
              onThemeModeChanged: _setThemeMode,
            ),
          );
        },
      ),
    );
  }
}

class _MainShell extends StatelessWidget {
  const _MainShell({
    required this.index,
    required this.pages,
    required this.onDestinationSelected,
    required this.onThemeModeChanged,
  });

  final int index;
  final List<Widget> pages;
  final ValueChanged<int> onDestinationSelected;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: onDestinationSelected,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'لوحة التحكم',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'المخزون',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle),
            label: 'إضافة هاتف',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner),
            label: 'المسح',
          ),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'المزيد'),
        ],
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate({
    required this.selectedStore,
    required this.storeRepository,
    required this.authRepository,
    required this.onStoreReady,
    required this.child,
  });

  final StoreMembership? selectedStore;
  final StoreRepository storeRepository;
  final AuthRepository authRepository;
  final FutureOr<void> Function(StoreMembership) onStoreReady;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (selectedStore == null) {
      return StoreGatePage(
        storeRepository: storeRepository,
        authRepository: authRepository,
        onReady: onStoreReady,
      );
    }
    return child;
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../core/network/server_api.dart';
import '../../../core/settings/settings_repository.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    this.onThemeModeChanged,
    this.onLocaleChanged,
    this.api,
  });
  final SettingsRepository settings;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<String>? onLocaleChanged;
  final ServerApi? api;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _theme = 'system';
  String _locale = 'ar';
  final _serverUrl = TextEditingController();
  String? _serverMessage;
  DateTime? _lastSuccessfulConnection;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final theme = await widget.settings.getThemeMode();
    final locale = await widget.settings.getLocale();
    final serverUrl = await widget.api?.baseUrl;
    final lastConnection = await widget.settings.getLastSuccessfulConnection();
    if (!mounted) return;
    setState(() {
      _theme = theme;
      _locale = locale;
      _serverUrl.text = serverUrl ?? ServerApi.defaultBaseUrl;
      _lastSuccessfulConnection = lastConnection;
    });
  }

  Future<void> _saveServerAddress() async {
    try {
      await widget.api?.setBaseUrl(_serverUrl.text);
      final available = await widget.api?.isAvailable() ?? false;
      if (available) {
        final connectedAt = DateTime.now();
        await widget.settings.setLastSuccessfulConnection(connectedAt);
        if (mounted) {
          setState(() {
            _lastSuccessfulConnection = connectedAt;
            _serverMessage = 'الخادم متصل';
          });
        }
      } else if (mounted) {
        setState(() {
          _serverMessage =
              'تم حفظ العنوان، والخادم غير متاح حالياً. تبقى البيانات على هذا الهاتف.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _serverMessage = error.toString());
    }
  }

  @override
  void dispose() {
    _serverUrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('خادم المزامنة', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _serverUrl,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'عنوان الكمبيوتر على شبكة Wi-Fi',
              hintText: 'http://computer-address:8000',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _saveServerAddress,
            icon: const Icon(Icons.wifi_find),
            label: const Text('حفظ وفحص الاتصال'),
          ),
          if (_serverMessage != null) Text(_serverMessage!),
          Text(
            _lastSuccessfulConnection == null
                ? 'آخر اتصال ناجح: لم يتم الاتصال بعد'
                : 'آخر اتصال ناجح: ${_lastSuccessfulConnection!.toString()}',
          ),
          const Divider(height: 32),
          Text('المظهر', style: Theme.of(context).textTheme.titleMedium),
          RadioListTile<String>(
            title: const Text('افتراضي للنظام'),
            value: 'system',
            groupValue: _theme,
            onChanged: (value) async {
              if (value != null) {
                await widget.settings.setThemeMode(value);
                widget.onThemeModeChanged?.call(switch (value) {
                  'light' => ThemeMode.light,
                  'dark' => ThemeMode.dark,
                  _ => ThemeMode.system,
                });
                setState(() => _theme = value);
              }
            },
          ),
          RadioListTile<String>(
            title: const Text('فاتح'),
            value: 'light',
            groupValue: _theme,
            onChanged: (value) async {
              if (value != null) {
                await widget.settings.setThemeMode(value);
                widget.onThemeModeChanged?.call(switch (value) {
                  'light' => ThemeMode.light,
                  'dark' => ThemeMode.dark,
                  _ => ThemeMode.system,
                });
                setState(() => _theme = value);
              }
            },
          ),
          RadioListTile<String>(
            title: const Text('داكن'),
            value: 'dark',
            groupValue: _theme,
            onChanged: (value) async {
              if (value != null) {
                await widget.settings.setThemeMode(value);
                widget.onThemeModeChanged?.call(switch (value) {
                  'light' => ThemeMode.light,
                  'dark' => ThemeMode.dark,
                  _ => ThemeMode.system,
                });
                setState(() => _theme = value);
              }
            },
          ),
          const Divider(),
          Text('اللغة', style: Theme.of(context).textTheme.titleMedium),
          RadioListTile<String>(
            title: const Text('العربية — RTL'),
            value: 'ar',
            groupValue: _locale,
            onChanged: (value) async {
              if (value != null) {
                await widget.settings.setLocale(value);
                widget.onLocaleChanged?.call(value);
                setState(() => _locale = value);
              }
            },
          ),
          RadioListTile<String>(
            title: const Text('English — LTR'),
            value: 'en',
            groupValue: _locale,
            onChanged: (value) async {
              if (value != null) {
                await widget.settings.setLocale(value);
                widget.onLocaleChanged?.call(value);
                setState(() => _locale = value);
              }
            },
          ),
        ],
      ),
    );
  }
}

import 'package:shared_preferences/shared_preferences.dart';

class SettingsRepository {
  static const _themeKey = 'theme_mode';
  static const _localeKey = 'locale';
  static const _lastSuccessfulConnectionKey =
      'phonestock_last_successful_connection';

  Future<String> getThemeMode() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_themeKey) ?? 'system';
  }

  Future<void> setThemeMode(String value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_themeKey, value);
  }

  Future<String> getLocale() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_localeKey) ?? 'ar';
  }

  Future<void> setLocale(String value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_localeKey, value);
  }

  Future<DateTime?> getLastSuccessfulConnection() async {
    final preferences = await SharedPreferences.getInstance();
    final value = preferences.getString(_lastSuccessfulConnectionKey);
    return value == null ? null : DateTime.tryParse(value)?.toLocal();
  }

  Future<void> setLastSuccessfulConnection(DateTime value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _lastSuccessfulConnectionKey,
      value.toUtc().toIso8601String(),
    );
  }
}

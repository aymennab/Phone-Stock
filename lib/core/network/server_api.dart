import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ServerApiException implements Exception {
  const ServerApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ServerApi {
  ServerApi({http.Client? client, FlutterSecureStorage? secureStorage})
    : _client = client ?? http.Client(),
      _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const defaultBaseUrl = String.fromEnvironment(
    'PHONESTOCK_SERVER_URL',
    defaultValue: '',
  );
  static const _serverUrlKey = 'phonestock_server_url';
  static const _accessTokenKey = 'phonestock_access_token';
  static const _refreshTokenKey = 'phonestock_refresh_token';
  static const _userIdKey = 'phonestock_user_id';
  static const _emailKey = 'phonestock_email';

  final http.Client _client;
  final FlutterSecureStorage _secureStorage;
  bool _refreshing = false;

  Future<String> get baseUrl async {
    final preferences = await SharedPreferences.getInstance();
    return (preferences.getString(_serverUrlKey) ?? defaultBaseUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
  }

  Future<void> setBaseUrl(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme)) {
      throw const FormatException(
        'أدخل عنوان الخادم المحلي بصيغة http://عنوان-الكمبيوتر:8000',
      );
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _serverUrlKey,
      value.trim().replaceFirst(RegExp(r'/+$'), ''),
    );
  }

  Future<bool> isAvailable() async {
    try {
      final url = await baseUrl;
      if (url.isEmpty) return false;
      final response = await _client
          .get(Uri.parse('$url/health'))
          .timeout(const Duration(seconds: 3));
        if (response.statusCode != 200) return false;
        final decoded = jsonDecode(response.body);
        return decoded is Map<String, dynamic> && decoded['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> get(String path, {bool authenticated = true}) =>
      _request('GET', path, authenticated: authenticated);

  Future<List<dynamic>> getList(
    String path, {
    bool authenticated = true,
  }) async => _requestList(path, authenticated: authenticated);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, Object?>? body,
    bool authenticated = true,
  }) => _request('POST', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> uploadImage(
    String deviceId,
    File file, {
    required String operationId,
    required String clientId,
    bool isPrimary = false,
    int sortOrder = 0,
  }) async {
    final bytes = await file.readAsBytes();
    final url = await baseUrl;
    final headers = <String, String>{
      'Content-Type': _imageMime(file.path),
      'Accept': 'application/json',
      'X-Operation-ID': operationId,
      'X-Client-ID': clientId,
      'X-Image-Primary': '$isPrimary',
      'X-Image-Sort-Order': '$sortOrder',
    };
    final access = await _secureStorage.read(key: _accessTokenKey);
    if (access != null) headers['Authorization'] = 'Bearer $access';
    final response = await _client
        .post(
          Uri.parse('$url/devices/$deviceId/images'),
          headers: headers,
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 401 && await _refreshSession()) {
      return uploadImage(
        deviceId,
        file,
        operationId: operationId,
        clientId: clientId,
        isPrimary: isPrimary,
        sortOrder: sortOrder,
      );
    }
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerApiException(
        decoded['detail']?.toString() ?? 'تعذر رفع الصورة',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<http.Response> downloadImage(String path) async {
    final url = await baseUrl;
    final headers = <String, String>{};
    final access = await _secureStorage.read(key: _accessTokenKey);
    if (access != null) headers['Authorization'] = 'Bearer $access';
    var response = await _client
        .get(Uri.parse('$url$path'), headers: headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 401 && await _refreshSession()) {
      final refreshed = await _secureStorage.read(key: _accessTokenKey);
      if (refreshed != null) {
        headers['Authorization'] = 'Bearer $refreshed';
        response = await _client
            .get(Uri.parse('$url$path'), headers: headers)
            .timeout(const Duration(seconds: 30));
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerApiException(
        'تعذر تنزيل الصورة (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    return response;
  }

  String _imageMime(String path) =>
      switch (path.toLowerCase().split('.').last) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool authenticated = true,
    bool allowRefresh = true,
  }) async {
    final url = await baseUrl;
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (authenticated) {
      final access = await _secureStorage.read(key: _accessTokenKey);
      if (access != null) headers['Authorization'] = 'Bearer $access';
    }
    http.Response response;
    try {
      final uri = Uri.parse('$url$path');
      final request = method == 'GET'
          ? _client.get(uri, headers: headers)
          : _client.post(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            );
      response = await request.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ServerApiException('انتهت مهلة الاتصال بالخادم');
    } on http.ClientException {
      throw const ServerApiException(
        'الخادم غير متاح. بقيت البيانات المحلية محفوظة.',
      );
    } on FormatException {
      throw const ServerApiException('عنوان الخادم غير صالح');
    }
    if (response.statusCode == 401 &&
        authenticated &&
        allowRefresh &&
        !_refreshing) {
      final didRefresh = await _refreshSession();
      if (didRefresh)
        return _request(
          method,
          path,
          body: body,
          authenticated: authenticated,
          allowRefresh: false,
        );
    }
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerApiException(
        decoded['detail']?.toString() ??
            'طلب الخادم فشل (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<List<dynamic>> _requestList(
    String path, {
    bool authenticated = true,
  }) async {
    final url = await baseUrl;
    final headers = <String, String>{'Accept': 'application/json'};
    if (authenticated) {
      final access = await _secureStorage.read(key: _accessTokenKey);
      if (access != null) headers['Authorization'] = 'Bearer $access';
    }
    http.Response response;
    try {
      response = await _client
          .get(Uri.parse('$url$path'), headers: headers)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ServerApiException('انتهت مهلة الاتصال بالخادم');
    } on http.ClientException {
      throw const ServerApiException(
        'الخادم غير متاح. بقيت البيانات المحلية محفوظة.',
      );
    }
    if (response.statusCode == 401 &&
        authenticated &&
        await _refreshSession()) {
      return _requestList(path, authenticated: authenticated);
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw const ServerApiException('استجابة الخادم غير صالحة');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerApiException(
        decoded is Map
            ? decoded['detail']?.toString() ?? 'طلب الخادم فشل'
            : 'طلب الخادم فشل',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! List)
      throw const ServerApiException('استجابة الخادم غير صالحة');
    return decoded;
  }

  Map<String, dynamic> _decode(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException();
    } catch (_) {
      throw const ServerApiException('استجابة الخادم غير صالحة');
    }
  }

  Future<bool> _refreshSession() async {
    if (_refreshing) return false;
    _refreshing = true;
    try {
      final refresh = await _secureStorage.read(key: _refreshTokenKey);
      if (refresh == null) return false;
      final result = await post(
        '/auth/refresh',
        body: {'refresh_token': refresh},
        authenticated: false,
      );
      await saveSession(result);
      return true;
    } catch (_) {
      return false;
    } finally {
      _refreshing = false;
    }
  }

  Future<void> saveSession(Map<String, dynamic> result) async {
    await _secureStorage.write(
      key: _accessTokenKey,
      value: result['access_token'] as String?,
    );
    await _secureStorage.write(
      key: _refreshTokenKey,
      value: result['refresh_token'] as String?,
    );
    final user = result['user'] as Map<String, dynamic>?;
    if (user != null) {
      await _secureStorage.write(key: _userIdKey, value: user['id'] as String?);
      await _secureStorage.write(
        key: _emailKey,
        value: user['email'] as String?,
      );
    }
  }

  Future<Map<String, String?>> readSavedIdentity() async => {
    'id': await _secureStorage.read(key: _userIdKey),
    'email': await _secureStorage.read(key: _emailKey),
  };

  Future<String?> readAccessToken() =>
      _secureStorage.read(key: _accessTokenKey);
  Future<String?> readRefreshToken() =>
      _secureStorage.read(key: _refreshTokenKey);

  Future<void> clearSession() async {
    for (final key in [
      _accessTokenKey,
      _refreshTokenKey,
      _userIdKey,
      _emailKey,
    ]) {
      await _secureStorage.delete(key: key);
    }
  }

  void close() => _client.close();
}

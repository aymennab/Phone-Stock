import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/server_api.dart';
import '../domain/store_models.dart';

class StoreRepository {
  StoreRepository({ServerApi? api}) : _api = api ?? ServerApi();

  final ServerApi _api;
  static const _membershipsKey = 'phonestock_cached_memberships';

  Future<String> createStore(String name) async {
    final response = await _api.post('/stores', body: {'name': name.trim()});
    await memberships();
    return response['store_id'] as String;
  }

  Future<List<StoreMembership>> memberships() async {
    final cacheKey = await _cacheKey;
    try {
      final response = await _api.getList('/stores');
      final values = response.map((raw) {
        final data = raw as Map<String, dynamic>;
        return StoreMembership(
          storeId: data['store_id'] as String,
          storeName: data['name'] as String,
          role: data['role'] as String,
        );
      }).toList();
      await _saveMemberships(values, cacheKey);
      return values;
    } catch (_) {
      return _readCachedMemberships(cacheKey);
    }
  }

  Future<String> invitePartner({
    required String storeId,
    required String email,
  }) async {
    final response = await _api.post(
      '/stores/$storeId/invitations',
      body: {'email': email.trim()},
    );
    return response['token'] as String;
  }

  Future<String> acceptInvitation(String token) async {
    final response = await _api.post(
      '/stores/invitations/accept',
      body: {'token': token.trim()},
    );
    await memberships();
    return response['store_id'] as String;
  }

  Future<String> get _cacheKey async {
    final id = (await _api.readSavedIdentity())['id'] ?? 'anonymous';
    return '${_membershipsKey}_$id';
  }

  Future<void> _saveMemberships(
    List<StoreMembership> memberships,
    String cacheKey,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      cacheKey,
      jsonEncode(
        memberships
            .map(
              (membership) => {
                'store_id': membership.storeId,
                'store_name': membership.storeName,
                'role': membership.role,
              },
            )
            .toList(),
      ),
    );
  }

  Future<List<StoreMembership>> _readCachedMemberships(String cacheKey) async {
    final preferences = await SharedPreferences.getInstance();
    final cached = preferences.getString(cacheKey);
    if (cached == null) return [];
    try {
      return (jsonDecode(cached) as List).map((raw) {
        final value = raw as Map<String, dynamic>;
        return StoreMembership(
          storeId: value['store_id'] as String,
          storeName: value['store_name'] as String,
          role: value['role'] as String,
        );
      }).toList();
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }
}

import 'package:flutter/foundation.dart';

import '../../../core/network/server_api.dart';

class AuthIdentity {
  const AuthIdentity({required this.id, required this.email});
  final String id;
  final String email;
}

class AuthRepository {
  AuthRepository({ServerApi? api}) : api = api ?? ServerApi();

  final ServerApi api;
  final ValueNotifier<AuthIdentity?> identity = ValueNotifier(null);
  AuthIdentity? get currentUser => identity.value;

  Future<void> restoreSession() async {
    final saved = await api.readSavedIdentity();
    final id = saved['id'];
    final email = saved['email'];
    if (id != null && email != null) {
      identity.value = AuthIdentity(id: id, email: email);
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    final session = await api.post(
      '/auth/login',
      body: {'email': email, 'password': password},
      authenticated: false,
    );
    await api.saveSession(session);
    final user = session['user'] as Map<String, dynamic>;
    identity.value = AuthIdentity(
      id: user['id'] as String,
      email: user['email'] as String,
    );
  }

  Future<void> signUp({
    required String email,
    required String password,
    String? bootstrapCode,
    String? invitationToken,
  }) async {
    final session = await api.post(
      '/auth/register',
      body: {
        'email': email,
        'password': password,
        if (bootstrapCode?.trim().isNotEmpty == true)
          'bootstrap_code': bootstrapCode!.trim(),
        if (invitationToken?.trim().isNotEmpty == true)
          'invitation_token': invitationToken!.trim(),
      },
      authenticated: false,
    );
    await api.saveSession(session);
    final user = session['user'] as Map<String, dynamic>;
    identity.value = AuthIdentity(
      id: user['id'] as String,
      email: user['email'] as String,
    );
  }

  Future<void> resetPassword(String email) async {
    throw StateError('استعادة كلمة المرور تحتاج إلى مسؤول الخادم.');
  }

  Future<void> signOut() async {
    final refresh = await api.readRefreshToken();
    try {
      if (refresh != null) {
        await api.post('/auth/logout', body: {'refresh_token': refresh});
      }
    } catch (_) {
      // A laptop that is offline cannot revoke remotely; clear this device's
      // credentials and let the refresh token expire on the server.
    } finally {
      identity.value = null;
      await api.clearSession();
    }
  }
}

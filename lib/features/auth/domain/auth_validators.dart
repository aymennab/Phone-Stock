abstract final class AuthValidators {
  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'أدخل البريد الإلكتروني';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'أدخل بريداً إلكترونياً صحيحاً';
    }
    return null;
  }

  static String? password(String? value) {
    final password = value ?? '';
    if (password.length < 10) {
      return 'كلمة المرور يجب أن تكون 10 أحرف على الأقل';
    }
    return null;
  }
}

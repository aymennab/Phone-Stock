abstract final class StoreValidators {
  static String? storeName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'أدخل اسم المتجر';
    if (name.length > 100) return 'اسم المتجر طويل جداً';
    return null;
  }

  static String? invitationEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'أدخل البريد الإلكتروني للشريك';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'أدخل بريداً إلكترونياً صحيحاً';
    }
    return null;
  }

  static String? invitationToken(String? value) {
    final token = value?.trim() ?? '';
    if (token.isEmpty) return 'أدخل رمز الدعوة';
    if (token.length < 32) return 'رمز الدعوة غير صالح';
    return null;
  }
}

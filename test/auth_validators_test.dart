import 'package:flutter_test/flutter_test.dart';
import 'package:phonestock/features/auth/domain/auth_validators.dart';

void main() {
  group('AuthValidators', () {
    test('accepts a valid email', () {
      expect(AuthValidators.email('partner@example.com'), isNull);
    });

    test('rejects empty and malformed email', () {
      expect(AuthValidators.email(''), isNotNull);
      expect(AuthValidators.email('partner@invalid'), isNotNull);
    });

    test('requires a password of at least ten characters', () {
      expect(AuthValidators.password('short'), isNotNull);
      expect(AuthValidators.password('secure-password'), isNull);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:phonestock/features/store/domain/store_validators.dart';

void main() {
  group('StoreValidators', () {
    test('requires a usable store name', () {
      expect(StoreValidators.storeName(''), isNotNull);
      expect(StoreValidators.storeName('متجر الهاتف'), isNull);
    });

    test('validates invitation email', () {
      expect(StoreValidators.invitationEmail('partner@example.com'), isNull);
      expect(StoreValidators.invitationEmail('invalid'), isNotNull);
    });

    test('requires a sufficiently long invitation token', () {
      expect(StoreValidators.invitationToken('short'), isNotNull);
      expect(
        StoreValidators.invitationToken('32charactersxxxxxxxxxxxxxxxxxxxxxxx'),
        isNull,
      );
    });
  });
}

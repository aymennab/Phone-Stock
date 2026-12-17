import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:phonestock/features/auth/data/auth_repository.dart';
import 'package:phonestock/features/auth/presentation/auth_page.dart';
import 'package:phonestock/core/network/server_api.dart';
import 'package:phonestock/features/store/data/store_repository.dart';
import 'package:phonestock/features/store/domain/store_models.dart';
import 'package:phonestock/features/store/presentation/store_gate_page.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockStoreRepository extends Mock implements StoreRepository {}

void main() {
  testWidgets('AuthPage submits valid credentials to repository', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = MockAuthRepository();
    when(() => repository.api).thenReturn(ServerApi());

    when(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(Exception('mock sign-in'));

    await tester.pumpWidget(
      MaterialApp(home: AuthPage(repository: repository)),
    );

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'http://localhost:8000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('emailField')),
      'partner@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('passwordField')),
      'secure-password',
    );
    await tester.tap(find.text('دخول'));
    await tester.pump();

    verify(
      () => repository.signIn(
        email: 'partner@example.com',
        password: 'secure-password',
      ),
    ).called(1);
  });

  testWidgets('StoreGate creates a store through the repository', (
    tester,
  ) async {
    final storeRepository = MockStoreRepository();
    final authRepository = MockAuthRepository();

    when(storeRepository.memberships)
        .thenAnswer((_) async => <StoreMembership>[]);
    when(() => storeRepository.createStore(any()))
        .thenAnswer((_) async => 'store-id');

    await tester.pumpWidget(
      MaterialApp(
        home: StoreGatePage(
          storeRepository: storeRepository,
          authRepository: authRepository,
          onReady: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'متجر الهاتف');
    await tester.tap(find.text('إنشاء متجر'));
    await tester.pumpAndSettle();

    verify(() => storeRepository.createStore('متجر الهاتف')).called(1);
  });
}

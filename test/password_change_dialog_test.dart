import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/screens/account/password_change_dialog.dart';

void main() {
  testWidgets(
    'mantiene las nuevas contraseñas cuando falla la contraseña actual',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => PasswordChangeDialog(
                    onSave: (_, __) async {
                      throw const PasswordChangeFailure(
                        'wrong-current-password',
                      );
                    },
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('current-password')),
        'clave-incorrecta',
      );
      await tester.enterText(
        find.byKey(const ValueKey('new-password')),
        'NuevaClave123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('confirm-password')),
        'NuevaClave123',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'La contraseña actual no es correcta. Verifícala e inténtalo de nuevo.',
        ),
        findsOneWidget,
      );
      expect(find.byType(PasswordChangeDialog), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('new-password')),
            )
            .controller!
            .text,
        'NuevaClave123',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('confirm-password')),
            )
            .controller!
            .text,
        'NuevaClave123',
      );
    },
  );
}

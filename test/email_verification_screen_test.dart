import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/screens/auth/email_verification_screen.dart';

void main() {
  testWidgets('verification screen can return to the sign-in page',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    const EmailVerificationScreen(email: 'bad@example.com'),
              ),
            ),
            child: const Text('Open verification'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open verification'));
    await tester.pumpAndSettle();
    expect(find.text('Corregir correo'), findsOneWidget);
    expect(find.text('Volver al inicio'), findsOneWidget);

    await tester.tap(find.text('Volver al inicio'));
    await tester.pumpAndSettle();
    expect(find.text('Open verification'), findsOneWidget);
  });

  testWidgets('correct email action asks only for the new email',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: EmailVerificationScreen(email: 'bad@example.com'),
    ));

    await tester.tap(find.text('Corregir correo'));
    await tester.pumpAndSettle();

    expect(find.text('Contraseña de la cuenta'), findsNothing);
    expect(find.text('Actualizar correo'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);

    await tester.enterText(
        find.byType(TextFormField), 'persona+corregida@gmail.com');
    await tester.tap(find.text('Actualizar correo'));
    await tester.pump();
    expect(
      find.text(
          'Antes de @, solo usa letras, números, punto (.) y guion bajo (_).'),
      findsOneWidget,
    );
  });
}

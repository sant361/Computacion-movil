import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:streaming_app/screens/auth/login_screen.dart';

/// Prueba de interfaz (widget test): abre la pantalla de Login sin
/// necesitar un emulador ni un celular conectado.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpLogin(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
  }

  testWidgets('muestra los campos de usuario y contraseña, y el botón LOGIN',
      (tester) async {
    await pumpLogin(tester);

    expect(find.text('Correo electrónico'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('LOGIN'), findsOneWidget);
  });

  testWidgets(
      'muestra errores de validación si se intenta entrar con campos vacíos',
      (tester) async {
    await pumpLogin(tester);

    await tester.tap(find.text('LOGIN'));
    await tester.pump();

    expect(find.text('Ingresa tu correo'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña'), findsOneWidget);
  });

  testWidgets('rechaza dominios de correo que no están permitidos',
      (tester) async {
    await pumpLogin(tester);

    await tester.enterText(
        find.byType(TextFormField).first, 'persona@example.com');
    await tester.tap(find.text('LOGIN'));
    await tester.pump();

    expect(
      find.text(
          'El correo debe terminar en @gmail.com, @hotmail.com, @outlook.com o @icloud.com.'),
      findsOneWidget,
    );
  });

  testWidgets('avisa al intentar escribir símbolos en el correo',
      (tester) async {
    await pumpLogin(tester);

    final emailField = find.byType(TextFormField).first;
    await tester.enterText(emailField, 'persona+tag@gmail.com');
    await tester.tap(find.text('LOGIN'));
    await tester.pump();

    expect(tester.widget<TextFormField>(emailField).controller!.text, isEmpty);
    expect(
      find.text(
          'Antes de @, solo usa letras, números, punto (.) y guion bajo (_).'),
      findsOneWidget,
    );
  });

  testWidgets('el ícono del ojo alterna si la contraseña se ve o no',
      (tester) async {
    await pumpLogin(tester);

    expect(find.byIcon(Icons.visibility_off), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });
}

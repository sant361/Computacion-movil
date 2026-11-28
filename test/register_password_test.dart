import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/screens/auth/register_screen.dart';

void main() {
  testWidgets('nombre admite espacios y las dos contraseñas los bloquean',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
    final fields = find.byType(TextFormField);

    await tester.enterText(fields.at(0), 'Ana María López');
    await tester.enterText(fields.at(2), 'secreta clave');
    await tester.enterText(fields.at(3), 'secreta clave');
    await tester.tap(find.text('REGISTRARME'));
    await tester.pump();

    expect(tester.widget<TextFormField>(fields.at(0)).controller!.text,
        'Ana María López');
    expect(
        tester.widget<TextFormField>(fields.at(2)).controller!.text, isEmpty);
    expect(
        tester.widget<TextFormField>(fields.at(3)).controller!.text, isEmpty);
    expect(find.text('La contraseña no debe contener espacios.'),
        findsNWidgets(2));
  });

  testWidgets(
      'registro valida el nombre y el proveedor antes de crear la cuenta',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
    await tester.enterText(find.byType(TextFormField).at(0), 'Maria123');
    await tester.enterText(
        find.byType(TextFormField).at(1), 'persona@proton.me');

    await tester.tap(find.text('REGISTRARME'));
    await tester.pump();

    expect(
        find.text(
            'Usa solo letras y espacios en el nombre (máximo 30 caracteres).'),
        findsOneWidget);
    expect(
      find.text(
          'El correo debe terminar en @gmail.com, @hotmail.com, @outlook.com o @icloud.com.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'las contraseñas se revelan independientemente y validan coincidencia',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(2), 'abcdef');
    await tester.enterText(fields.at(3), 'abcdeg');
    await tester.pump();
    expect(find.text('Longitud mínima cumplida'), findsOneWidget);
    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();
    final inputs =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(inputs[2].obscureText, isFalse);
    expect(inputs[3].obscureText, isTrue);
    await tester.tap(find.text('REGISTRARME'));
    await tester.pump();
    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
  });
}

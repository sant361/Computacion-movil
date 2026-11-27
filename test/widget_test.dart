import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaming_app/screens/payments/plans_screen.dart';

void main() {
  testWidgets('consultar Premium muestra su precio sin activar una compra', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PlansScreen()));
    await tester.tap(find.text('Plan Premium'));
    await tester.pump();
    expect(find.textContaining(r'Plan Premium · $20 USD / mes'), findsOneWidget);
    expect(find.text('Plan Básico'), findsOneWidget);
    expect(find.text('Plan Estándar'), findsOneWidget);
  });
}

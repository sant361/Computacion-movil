import 'package:flutter/material.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});
  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  static const prices = {'Básico': 5, 'Estándar': 10, 'Premium': 20};
  String selected = 'Básico';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Planes')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      for (final entry in prices.entries)
        RadioListTile<String>(value: entry.key, groupValue: selected,
          title: Text('Plan ${entry.key}'), subtitle: Text('\$${entry.value} USD / mes'),
          onChanged: (value) => setState(() => selected = value!)),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Plan $selected · \$${prices[selected]} USD / mes. Las compras estarán disponibles próximamente.'),
      ),
    ]),
  );
}

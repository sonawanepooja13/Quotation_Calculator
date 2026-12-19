import 'package:flutter/material.dart';

import 'material_labor_calculator.dart';

void main() {
  runApp(const CalculatorApp());
}

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Material & Labor Calculator',
      debugShowCheckedModeBanner: false,
      home: MaterialLaborCalculator(),
    );
  }
}

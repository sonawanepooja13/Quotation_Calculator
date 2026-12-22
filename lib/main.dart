import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'material_labor_calculator.dart';

void main() {
  runApp(const CalculatorApp());
}

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SAARK • Material & Labor Calculator',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: GoogleFonts.inter().fontFamily,
        scaffoldBackgroundColor: const Color(0xFF0F1115),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF26B2A),
          secondary: Color(0xFF22C55E),
          surface: Color(0xFF171A21),
        ),
      ),
      home: const MaterialLaborCalculator(),
    );
  }
}

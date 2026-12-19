import 'package:calculator_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const CalculatorApp());
    await tester.pump();
    expect(find.text('Material & Labor Calculator'), findsWidgets);
  });
}

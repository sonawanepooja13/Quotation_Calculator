import 'package:calculator_app/bom_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('catalog asset loads', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = await loadMaterialCatalog();
    print('catalog size: ${c.length}');
    expect(c.length, greaterThan(500));
  });
}

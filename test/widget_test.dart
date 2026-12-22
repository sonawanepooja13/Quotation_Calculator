import 'dart:convert';
import 'dart:io';

import 'package:calculator_app/main.dart';
import 'package:calculator_app/material_labor_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Map<String, dynamic>> catalog;

  setUpAll(() {
    final raw = File('assets/material_catalog.json').readAsStringSync();
    catalog = (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  });

  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const CalculatorApp());
    await tester.pump();
    expect(find.text('Material & Labor Calculator'), findsWidgets);
    // Pump HP and Pump current start blank by default
    expect(find.text('Enter HP'), findsOneWidget);
    expect(find.text('Auto if blank'), findsOneWidget);
    expect(find.text('Enter Pump HP'), findsWidgets);
    expect(find.text('Waiting for pump data'), findsOneWidget);
  });

  testWidgets('entering HP and current updates live controller sizing',
      (WidgetTester tester) async {
    await tester.pumpWidget(const CalculatorApp());
    await tester.pump();

    // Enter 20 HP and 40 A (default 3 pumps, 3 VFDs) -> MVFD >=15 & <25 -> SKU 4
    await tester.enterText(find.widgetWithText(TextField, 'Enter HP'), '20');
    await tester.enterText(find.widgetWithText(TextField, 'Auto if blank'), '40');
    await tester.pump();
    expect(find.text('SKU 4'), findsWidgets);
    expect(find.text('14.9 kW (20 HP)'), findsOneWidget);
    expect(find.text('120 A'), findsOneWidget);

    // Changing to 30 HP switches live controller to SKU 5 (>=25 HP MVFD)
    await tester.enterText(find.widgetWithText(TextField, 'Enter HP'), '30');
    await tester.pump();
    expect(find.text('SKU 5'), findsWidgets);
  });

  testWidgets('full end-to-end flow: BOM, PIN 8520 labour, customer %, reset, desktop layout',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: MaterialLaborCalculator(initialCatalog: catalog),
      ),
    );
    await tester.pumpAndSettle();

    // Catalog badge shows loaded SKU count
    expect(find.text('${catalog.length} SKUs ready'), findsOneWidget);

    // Enter 20 HP & 40 A and calculate BOM
    await tester.enterText(find.widgetWithText(TextField, 'Enter HP'), '20');
    await tester.enterText(find.widgetWithText(TextField, 'Auto if blank'), '40');
    await tester.pump();

    final calcBtn = find.text('Calculate BOM');
    await tester.ensureVisible(calcBtn);
    await tester.tap(calcBtn);
    await tester.pumpAndSettle();

    // BOM table & criteria render cleanly with zero overflow
    expect(find.text('BILL OF MATERIALS'), findsOneWidget);
    expect(find.text('GRAND TOTAL'), findsOneWidget);
    expect(find.text('THREE POLE MCCB'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Labour charges start hidden; wrong PIN rejected; 8520 unlocks
    final listScrollable = find.byType(Scrollable).first;
    final showLabor = find.text('Show Labour Charges');
    await tester.scrollUntilVisible(showLabor, 400, scrollable: listScrollable);
    await tester.ensureVisible(showLabor);
    await tester.pumpAndSettle();
    await tester.tap(showLabor);
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '4-digit PIN'), '1234');
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid PIN'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '4-digit PIN'), '8520');
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Labour Charges'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);

    // Hide re-locks labour row
    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(find.text('Show Labour Charges'), findsOneWidget);

    // Customer Percentage Criteria reveals final amount after clicking Show Amount
    final pctField = find.widgetWithText(TextField, 'Enter percentage (e.g. 10)');
    await tester.scrollUntilVisible(pctField, 250, scrollable: listScrollable);
    await tester.ensureVisible(pctField);
    await tester.pumpAndSettle();
    await tester.enterText(pctField, '10');
    await tester.tap(find.text('Show Amount'));
    await tester.pumpAndSettle();
    expect(find.text('Customer Percentage (10%)'), findsOneWidget);
    expect(find.text('FINAL AMOUNT (WITH CUSTOMER %)'), findsOneWidget);

    // Reset clears BOM and restores blank defaults
    final resetBtn = find.text('Reset');
    await tester.scrollUntilVisible(resetBtn, -400, scrollable: listScrollable);
    await tester.ensureVisible(resetBtn);
    await tester.pumpAndSettle();
    await tester.tap(resetBtn);
    await tester.pumpAndSettle();
    expect(find.text('BILL OF MATERIALS'), findsNothing);
    expect(find.text('Enter HP'), findsOneWidget);
    expect(find.text('Auto if blank'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow mobile viewport renders without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: MaterialLaborCalculator(initialCatalog: catalog),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Material & Labor Calculator'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

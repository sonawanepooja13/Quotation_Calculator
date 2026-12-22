import 'dart:convert';
import 'dart:io';

import 'package:calculator_app/bom_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Map<String, dynamic>> catalog;

  setUpAll(() {
    final raw = File('assets/material_catalog.json').readAsStringSync();
    catalog = (jsonDecode(raw) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  });

  Map<String, dynamic> referenceInputs() => {
        'product_type': 'HYPN',
        'pump_model': 'Submersible Pump',
        'switchgear_make': 'Schneider',
        'panel_application': 'DOMESTIC',
        'vfd_make': 'Delta',
        'phase': '3PH',
        'pump_current': '4',
        'pump_hp': '2',
        'num_pumps': 2,
        'starter_type': 'DOL',
        'num_vfd': 1,
        'multivfd_bypass': 'NO',
        'panel_type': 'INDOOR',
        'input_wire_type': '5 meter',
        'output_wire_multiplier': 9,
      };

  test('uses the PDF unit price for a matching generated BOM item', () {
    final result = calculateBom(referenceInputs(), catalog);
    final bom = (result['bom'] as List).cast<Map<String, dynamic>>();

    expect(result['price_source'], 'material_catalog');
    final ct = bom.firstWhere(
      (item) => item['Item_Name'] == '30amp CT With Wire (3 HOLE )',
    );
    expect(ct['Qty'], 2);
    expect(ct['DP'], greaterThan(0));
    expect(ct['Price Source'], 'FINAL UPDATE SHEET PRICE');
    expect(
      result['grand_total'],
      result['material_total'] + result['labor_cost'],
    );
    expect(result['total_adjustment'], 0);
  });

  test('uses the DLC 2-pump 3-HP PDF reference prices', () {
    final result = calculateBom({
      'product_type': 'HYPN',
      'pump_model': 'Submersible Pump',
      'switchgear_make': 'Schneider',
      'panel_application': 'DOMESTIC',
      'phase': '3PH',
      'pump_current': '6',
      'pump_hp': '3',
      'num_pumps': 2,
      'starter_type': 'DOL',
      'num_vfd': 0,
      'olr_required': 'NO',
      'indicator_required': 'NO',
      'panel_type': 'INDOOR',
      'thermal_protection': 'NO',
      'humidity_protection': 'NO',
      'input_wire_type': '5 meter',
      'output_wire_multiplier': 9,
    }, catalog);
    final bom = (result['bom'] as List).cast<Map<String, dynamic>>();

    final controller = bom.firstWhere((item) => item['Category'] == 'Controller');
    expect(controller['Item_Name'], 'DLC02');
    expect(controller['DP'], greaterThan(0));
    expect(controller['Price Source'], 'FINAL UPDATE SHEET PRICE');

    final labor = result['labor_cost'] as num;
    expect(labor, 800);

    final pdfItemSequence = <String>[
      'DLC02', 'DLC POWER SUPPLY', '30amp CT With Wire (2 HOLE)',
      'MCB 3P 16A', 'CONTACTOR 1201 M7', 'CTS 6U RED', 'CTS 6U YELLOW',
      'EP - 2.5/4U', 'EP - 6/10U', 'END LOCK CA802', 'Din Rail 35X7.5',
      'CABLE TREY 25X60 BTYPE', 'METAL BOX', 'WIRE 0.5 SQMM RED',
      'WIRE 0.5 SQMM YELLOW', 'WIRE 0.5 SQMM BLUE', 'WIRE 0.5 SQMM BLACK',
      'WIRE 0.5 SQMM GREY', 'WIRE 2.5 SQMM RED', 'WIRE 2.5 SQMM YELLOW',
      'WIRE 2.5 SQMM BLUE', 'Lugs End Sleeve',
      'Spiral Sleeve', 'Cable Tie', 'Gasket', '3 Pole selector switch',
      'NO Element', 'ALUMINIUM PLATE', 'Door Lock', 'Door Key', 'FERRULE',
      'Z CLAMP',
    ];

    final actualNames = bom.map((item) => '${item['Item_Name']}'.replaceAll(RegExp(r'\s+'), ' ').trim()).toList();
    var previousIndex = -1;
    for (final expectedName in pdfItemSequence) {
      final index = actualNames.indexWhere(
        (name) => name.toUpperCase().contains(expectedName.toUpperCase()),
      );
      expect(index, isNonNegative,
          reason: 'Missing PDF sequence item: $expectedName | Actual: ${actualNames.join(', ')}');
      expect(index, greaterThanOrEqualTo(previousIndex),
          reason: 'Out-of-order PDF item: $expectedName (index $index < $previousIndex) | Actual: ${actualNames.join(', ')}');
      previousIndex = index;
    }
  });

  test('keeps pump- and VFD-dependent quantities dynamic', () {
    final inputs = referenceInputs()
      ..['num_pumps'] = 3
      ..['num_vfd'] = 2;
    final result = calculateBom(inputs, catalog);
    final bom = (result['bom'] as List).cast<Map<String, dynamic>>();

    final vfd = bom.firstWhere((item) => item['Category'] == 'VFD');
    final fan = bom.firstWhere((item) => item['Category'] == 'Fan');
    final airFilter = bom.firstWhere(
      (item) => item['Category'] == 'AIR FILTER',
    );
    expect(vfd['Qty'], 2);
    expect(fan['Qty'], 2);
    expect(airFilter['Qty'], 4);
    expect(
      result['grand_total'],
      result['material_total'] + result['labor_cost'],
    );
  });

  test('uses catalog fallback for a reference item with another HP rating', () {
    final inputs = referenceInputs()..['pump_hp'] = '5';
    final result = calculateBom(inputs, catalog);
    final bom = (result['bom'] as List).cast<Map<String, dynamic>>();

    final vfd = bom.firstWhere((item) => item['Category'] == 'VFD');
    expect(vfd['Qty'], 1);
    expect(vfd['Price Source'], isNot('Manual PDF reference'));
  });
}

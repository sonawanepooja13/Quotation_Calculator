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

    expect(
      result['price_source'],
      'manual_pdf_reference_with_catalog_fallback',
    );
    final controller = bom.firstWhere(
      (item) => item['Category'] == 'Controller',
    );
    expect(controller['Item_Name'], 'AI-PCU02 WITH HMI DISPLAY');
    expect(controller['Qty'], 1);
    expect(controller['DP'], 19500);
    expect(controller['Price Source'], 'Manual PDF reference');
    expect(
      result['grand_total'],
      result['material_total'] + result['labor_cost'],
    );
    expect(result['total_adjustment'], 0);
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

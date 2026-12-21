import 'dart:convert';
import 'dart:io';

import 'package:calculator_app/bom_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bom engine parity', () async {
    final raw = File('assets/material_catalog.json').readAsStringSync();
    final catalog = (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final inputsList = [
      {
        'product_type': 'HYPN',
        'pump_model': 'Submersible Pump',
        'switchgear_make': 'Schneider',
        'panel_application': 'DOMESTIC',
        'vfd_make': 'Delta',
        'phase': '3PH',
        'pump_current': '40',
        'pump_hp': '20',
        'num_pumps': 3,
        'starter_type': 'DOL',
        'num_vfd': 3,
        'multivfd_bypass': 'NO',
        'olr_required': 'NO',
        'indicator_required': 'NO',
        'panel_type': 'INDOOR',
        'thermal_protection': 'YES',
        'humidity_protection': 'NO',
        'input_wire_type': '5 meter',
        'output_wire_multiplier': 9,
        'contactor_make': 'Schneider',
        'olr_make': 'Schneider',
      },
      {
        'product_type': 'HYPN',
        'pump_model': 'Submersible Pump',
        'switchgear_make': 'L&T',
        'panel_application': 'INDUSTRIAL',
        'vfd_make': 'Delta',
        'phase': '1PH',
        'pump_current': '',
        'pump_hp': '2',
        'num_pumps': 2,
        'starter_type': 'AUTOMATIC SELECTOR',
        'num_vfd': 1,
        'multivfd_bypass': 'YES',
        'olr_required': 'YES',
        'indicator_required': 'YES',
        'panel_type': 'OUTDOOR',
        'thermal_protection': 'NO',
        'humidity_protection': 'YES',
        'input_wire_type': '10 meter',
        'output_wire_multiplier': 9,
        'contactor_make': 'L&T',
        'olr_make': 'L&T',
      },
      {
        'product_type': 'STP',
        'pump_model': 'Booster Pump',
        'switchgear_make': 'Siemens',
        'panel_application': 'INDUSTRIAL',
        'vfd_make': 'Danfoss',
        'phase': '3PH',
        'pump_current': '',
        'pump_hp': '30',
        'num_pumps': 4,
        'starter_type': 'AUTOMATIC SELECTOR',
        'num_vfd': 4,
        'multivfd_bypass': 'NO',
        'olr_required': 'YES',
        'indicator_required': 'YES',
        'panel_type': 'RITAL',
        'thermal_protection': 'YES',
        'humidity_protection': 'NO',
        'input_wire_type': '20 meter',
        'output_wire_multiplier': 12,
        'contactor_make': 'Siemens',
        'olr_make': 'Siemens',
      },
    ];

    final out = <Map<String, dynamic>>[];
    for (final inp in inputsList) {
      final r = calculateBom(Map<String, dynamic>.from(inp), catalog);
      out.add({
        'values': r['values'],
        'bom': r['bom'],
        'material_total': r['material_total'],
        'labor_cost': r['labor_cost'],
        'grand_total': r['grand_total'],
      });
    }
    File('dart_actual.json').writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert(out));

    expect(out[0]['values']['controller_type'], 'HMI');
    expect(out[0]['values']['main_incomer_type'], 'THREE POLE MCCB');
    expect(out[0]['values']['contactor_count'], 0);
    expect(out[0]['values']['busbar_required'], true);

    expect(out[1]['values']['controller_type'], 'HMI');
    expect(out[1]['values']['main_incomer_type'], 'FOUR POLE YELLOW SWITCH');

    expect(out[2]['values']['controller_type'], 'HMI');
    expect(out[2]['values']['main_incomer_type'], 'FOUR POLE MCCB');

    for (final result in out) {
      final bom = (result['bom'] as List).cast<Map<String, dynamic>>();
      expect(bom.where((line) => line['SKU'] == 'NOT FOUND'), isEmpty);

      var materialTotal = 0.0;
      for (final line in bom) {
        final qty = (line['Qty'] as num).toDouble();
        final dp = (line['DP'] as num).toDouble();
        materialTotal += qty * dp;
      }
      expect(materialTotal, closeTo(result['material_total'] as num, 0.011));
      expect(
        (result['grand_total'] as num).toDouble(),
        closeTo(
          (result['material_total'] as num).toDouble() +
              (result['labor_cost'] as num).toDouble(),
          0.011,
        ),
      );
    }
  });
}

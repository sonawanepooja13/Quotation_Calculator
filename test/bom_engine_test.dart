import 'dart:convert';
import 'dart:io';

import 'package:calculator_app/bom_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Port of test_auto_panel_calculator.py — verifies the Dart engine matches
/// the workbook/ERP Python engine exactly.
void main() {
  late List<Map<String, dynamic>> catalog;

  Map<String, dynamic> sampleInputs() => {
    'product_type': 'HYPN',
    'pump_model': 'Submersible Pump',
    'switchgear_make': 'Schneider',
    'panel_application': 'DOMESTIC',
    'vfd_make': 'Delta',
    'phase': '3PH',
    'pump_current': '40',
    'pump_hp': '20',
    'num_pumps': '3',
    'starter_type': 'STARDELTA',
    'num_vfd': '3',
    'multivfd_bypass': 'NO',
    'olr_required': 'NO',
    'indicator_required': 'NO',
    'panel_type': 'INDOOR',
  };

  setUpAll(() {
    final raw = File('assets/material_catalog.json').readAsStringSync();
    catalog = (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  });

  test('matches workbook sample formulas', () {
    final v = calculateWorkbookValues(sampleInputs());
    expect(v['kilowatt'], 14.9);
    expect(v['individual_pump_current'], 40);
    expect(v['total_current'], 120);
    expect(v['controller_type'], 'HMI');
    expect(v['main_incomer_type'], 'THREE POLE MCCB');
    expect(v['contactor_count'], 0);
    expect(v['olr_count'], 0);
    expect(v['air_filter_count'], 4);
    expect(v['fan_count'], 2);
    expect(v['endlock_count'], 15);
    expect(v['cable_tray_count'], 6);
    expect(v['din_rail_count'], 3);
    expect(v['labor_cost'], 2250);
  });

  test('derives current when entry is blank', () {
    final inputs = sampleInputs()
      ..['pump_current'] = ''
      ..['num_vfd'] = '1';
    final v = calculateWorkbookValues(inputs);
    expect(v['individual_pump_current'], 40);
    expect(v['total_current'], 120);
  });

  test('HMI selection rejects invalid pump data', () {
    expect(
      () => hmiControllerSkuFor(pumpHp: 0, pumpCount: 2, vfdCount: 1),
      throwsArgumentError,
    );
  });

  test('auto controller follows workbook pump-count and HP bands', () {
    expect(hmiControllerSkuFor(pumpHp: 3, pumpCount: 1, vfdCount: 1), '1');
    expect(hmiControllerSkuFor(pumpHp: 2, pumpCount: 2, vfdCount: 1), '3');
    expect(hmiControllerSkuFor(pumpHp: 4, pumpCount: 1, vfdCount: 1), '2');
    expect(hmiControllerSkuFor(pumpHp: 10, pumpCount: 2, vfdCount: 2), '3');
    expect(hmiControllerSkuFor(pumpHp: 15, pumpCount: 2, vfdCount: 2), '4');
    expect(hmiControllerSkuFor(pumpHp: 26, pumpCount: 2, vfdCount: 2), '5');
  });

  test('automatic starter selects from hp', () {
    final low = calculateWorkbookValues(
      sampleInputs()
        ..['pump_hp'] = '5'
        ..['starter_type'] = 'Automatic Selector',
    );
    final high = calculateWorkbookValues(
      sampleInputs()
        ..['pump_hp'] = '20'
        ..['starter_type'] = 'Automatic Selector',
    );
    expect(low['starter_type'], 'DOL');
    expect(high['starter_type'], 'STARDELTA');
  });

  test('single phase input and output wire split', () {
    final inputs = sampleInputs()
      ..['phase'] = '1PH'
      ..['num_vfd'] = '1';
    final v = calculateWorkbookValues(inputs);
    final mockCatalog = <Map<String, dynamic>>[];
    for (final (sku, color, gauge) in [
      ('RED-IN', 'RED', '35'),
      ('BLACK-IN', 'BLACK', '35'),
      ('RED-OUT', 'RED', '2.5'),
      ('BLACK-OUT', 'BLACK', '2.5'),
    ]) {
      mockCatalog.add({
        'SKU': sku,
        'Category': 'Wire',
        'make': 'polycab',
        'SUB Category Type 1': color,
        'SUB Category Type 3': gauge,
        'Item Name': '$color WIRE $gauge SQMM',
        'DP': '10',
      });
    }
    final bom = buildWorkbookBom(inputs, v, mockCatalog);
    final wireLines = {
      for (final it in bom)
        if (['RED-IN', 'BLACK-IN', 'RED-OUT', 'BLACK-OUT'].contains(it['SKU']))
          '${it['SKU']}': it['Qty'],
    };
    expect(v['input_wire_per_conductor'], 2.5);
    expect(v['pump_output_wire_per_conductor'], 4.5);
    expect(wireLines['RED-IN'], 2.5);
    expect(wireLines['BLACK-IN'], 2.5);
    expect(wireLines['RED-OUT'], 4.5);
    expect(wireLines['BLACK-OUT'], 4.5);
  });

  test('rejects more vfds than pumps', () {
    final inputs = sampleInputs()
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '3';
    expect(() => calculateWorkbookValues(inputs), throwsArgumentError);
  });

  test('sample inputs build workbook sku rows', () {
    final inputs = sampleInputs()..['breaking_capacity'] = '25KA';
    final values = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, values, catalog);
    final skuQty = {for (final it in bom) '${it['SKU']}': it['Qty']};

    expect(skuQty['4'], 1);

    final controller = bom.firstWhere((it) => '${it['SKU']}' == '4');
    for (final f in [
      'Category',
      'make',
      'SUB Category Type 1',
      'SUB Category Type 2',
      'SUB Category Type 3',
      'Item Name',
      'Unit',
      'List Price',
      'DP Discount',
      'DP',
    ]) {
      expect(controller.containsKey(f), isTrue, reason: 'missing $f');
    }
    expect(controller['Unit'], 'Nos');
    expect(double.parse('${controller['List Price']}'), 70000);
    expect(double.parse('${controller['DP Discount']}'), 50);
  });

  test('selects controller by pump count and individual pump HP', () {
    final cases = [
      (pumpHp: '2', pumpCount: '1', vfdCount: '1', sku: '1'),
      (pumpHp: '4', pumpCount: '1', vfdCount: '1', sku: '2'),
      (pumpHp: '7.5', pumpCount: '2', vfdCount: '2', sku: '3'),
      (pumpHp: '12.5', pumpCount: '2', vfdCount: '2', sku: '4'),
      (pumpHp: '30', pumpCount: '2', vfdCount: '2', sku: '5'),
    ];

    for (final c in cases) {
      final inputs = sampleInputs()
        ..['pump_hp'] = c.pumpHp
        ..['num_pumps'] = c.pumpCount
        ..['num_vfd'] = c.vfdCount;
      final values = calculateWorkbookValues(inputs);
      final bom = buildWorkbookBom(inputs, values, catalog);
      final controller = bom.firstWhere(
        (item) => item['Category'] == 'Controller',
      );

      expect(
        controller['SKU'],
        c.sku,
        reason:
            '${c.pumpCount} pumps × ${c.pumpHp} HP with ${c.vfdCount} VFD(s)',
      );
    }
  });

  test('entered current totals use pump count for DLC and VFD count for HMI', () {
    final dlc = calculateWorkbookValues(sampleInputs()
      ..['pump_current'] = '6'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0');
    expect(dlc['total_current'], 12);

    final hmi = calculateWorkbookValues(sampleInputs()
      ..['pump_current'] = '6'
      ..['num_pumps'] = '3'
      ..['num_vfd'] = '2');
    expect(hmi['total_current'], 12);
  });

  test('controller and metal-box selection matrix', () {
    final dlcCases = <({int pumps, num hp, String? sku})>[
      (pumps: 1, hp: 3, sku: '533'),
      (pumps: 2, hp: 5, sku: '533'),
      (pumps: 3, hp: 10, sku: null),
      (pumps: 4, hp: 20, sku: null),
    ];

    for (final c in dlcCases) {
      final inputs = sampleInputs()
        ..['pump_hp'] = c.hp.toString()
        ..['num_pumps'] = c.pumps
        ..['num_vfd'] = '0';
      final values = calculateWorkbookValues(inputs);
      final bom = buildWorkbookBom(inputs, values, catalog);
      final metalBox = bom.firstWhere((item) => item['Category'] == 'Metal Box');
      if (c.sku != null) {
        expect(metalBox['SKU'], c.sku,
            reason: 'DLC ${c.pumps} pumps, ${c.hp} HP');
      } else {
        expect(metalBox['DP'], greaterThan(0),
            reason: 'DLC ${c.pumps} pumps, ${c.hp} HP');
      }
    }

    final hmiCases = <({int pumps, num hp, int vfdCount, String controllerSku})>[
      (pumps: 1, hp: 3, vfdCount: 1, controllerSku: '1'),
      (pumps: 1, hp: 5, vfdCount: 1, controllerSku: '2'),
      (pumps: 2, hp: 10, vfdCount: 2, controllerSku: '3'),
      (pumps: 2, hp: 20, vfdCount: 2, controllerSku: '4'),
      (pumps: 2, hp: 30, vfdCount: 2, controllerSku: '5'),
    ];

    for (final c in hmiCases) {
      final inputs = sampleInputs()
        ..['pump_hp'] = c.hp.toString()
        ..['num_pumps'] = c.pumps
        ..['num_vfd'] = c.vfdCount;
      final values = calculateWorkbookValues(inputs);
      final bom = buildWorkbookBom(inputs, values, catalog);
      final controller = bom.firstWhere((item) => item['Category'] == 'Controller');
      expect(controller['SKU'], c.controllerSku,
          reason: 'HMI ${c.pumps} pumps, ${c.hp} HP');
    }
  });

  test('controller family is automatic from VFD count', () {
    final dlc = calculateWorkbookValues(sampleInputs()..['num_vfd'] = '0');
    expect(dlc['controller_type'], 'DLC');

    final hmi = calculateWorkbookValues(sampleInputs()..['num_vfd'] = '1');
    expect(hmi['controller_type'], 'HMI');
  });

  test('full DLC and HMI material-selection matrix has no invented rows', () {
    final missing = <String>[];

    for (final pumps in [1, 2, 3, 4, 5, 6]) {
      for (final phase in ['3PH', '1PH']) {
        for (final starter in ['DOL', 'STARDELTA']) {
          final dlcInputs = sampleInputs()
            ..['pump_hp'] = '20'
            ..['pump_current'] = '40'
            ..['num_pumps'] = pumps
            ..['num_vfd'] = '0'
            ..['phase'] = phase
            ..['starter_type'] = starter
            ..['panel_application'] = 'INDUSTRIAL'
            ..['olr_required'] = 'YES';
          final dlcValues = calculateWorkbookValues(dlcInputs);
          final dlcBom = buildWorkbookBom(dlcInputs, dlcValues, catalog);
          for (final line in dlcBom) {
            if (line['SKU'] == 'NOT FOUND') {
              missing.add('DLC pumps=$pumps phase=$phase starter=$starter: '
                  '${line['Item_Name']}');
            }
          }

          final vfdCount = pumps == 1 ? 1 : pumps >= 3 ? 3 : 2;
          final hmiInputs = sampleInputs()
            ..['pump_hp'] = '20'
            ..['pump_current'] = '40'
            ..['num_pumps'] = pumps
            ..['num_vfd'] = vfdCount
            ..['phase'] = phase
            ..['starter_type'] = starter
            ..['panel_application'] = 'INDUSTRIAL'
            ..['olr_required'] = 'YES'
            ..['multivfd_bypass'] = 'NO';
          final hmiValues = calculateWorkbookValues(hmiInputs);
          final hmiBom = buildWorkbookBom(hmiInputs, hmiValues, catalog);
          for (final line in hmiBom) {
            if (line['SKU'] == 'NOT FOUND') {
              missing.add('HMI pumps=$pumps vfds=$vfdCount phase=$phase '
                  'starter=$starter: ${line['Item_Name']}');
            }
          }
        }
      }
    }

    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('DLC 2-pump BOM includes the matching metal box', () {
    final inputs = sampleInputs()
      ..['pump_hp'] = '3'
      ..['pump_current'] = '6'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'DOL';
    final values = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, values, catalog);
    final metalBox = bom.firstWhere((item) => item['Category'] == 'Metal Box');
    expect(metalBox['SKU'], '533');
  });

  test('OLR automatic selector follows workbook in industrial panels', () {
    final inputs = sampleInputs()
      ..['num_vfd'] = '0'
      ..['num_pumps'] = '3'
      ..['starter_type'] = 'DOL'
      ..['panel_application'] = 'INDUSTRIAL'
      ..['olr_required'] = 'Automatic Selector';
    final v = calculateWorkbookValues(inputs);
    expect(v['olr_count'], 3);
    expect(v['spp_count'], 1);
  });

  test('configurable input wire length', () {
    final inputs = sampleInputs()..['input_wire_type'] = '10 meter';
    final v = calculateWorkbookValues(inputs);
    expect(v['input_wire_per_conductor'], closeTo(3.33, 0.001));
  });

  test('configurable output wire multiplier', () {
    final inputs = sampleInputs()..['output_wire_multiplier'] = '15';
    final v = calculateWorkbookValues(inputs);
    expect(v['pump_output_wire_per_conductor'], closeTo(5.0, 0.001));
  });

  test('cts count dol starter', () {
    final inputs = sampleInputs()
      ..['starter_type'] = 'DOL'
      ..['num_vfd'] = '0';
    final v = calculateWorkbookValues(inputs);
    expect(v['output_cts_count'], 9);
  });

  test('cts count stardelta starter', () {
    final inputs = sampleInputs()
      ..['starter_type'] = 'STARDELTA'
      ..['num_vfd'] = '0';
    final v = calculateWorkbookValues(inputs);
    expect(v['output_cts_count'], 18);
  });

  test('cts per color 3phase', () {
    final inputs = sampleInputs()
      ..['starter_type'] = 'DOL'
      ..['num_vfd'] = '0';
    final v = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, v, catalog);
    final ctsItems = bom
        .where((it) => '${it['Item_Name']}'.contains('CTS 6U'))
        .toList();
    expect(ctsItems.length, 3);
    for (final cts in ctsItems) {
      expect(cts['Qty'], 3.0);
    }
  });

  test('control cts count dlc', () {
    final inputs = sampleInputs()..['num_vfd'] = '0';
    final v = calculateWorkbookValues(inputs);
    expect(v['control_cts_count'], 11);
  });

  test('control cts count hmi', () {
    final inputs = sampleInputs()..['num_vfd'] = '1';
    final v = calculateWorkbookValues(inputs);
    expect(v['control_cts_count'], 14);
  });

  test('MCB selection uses workbook minimum 10A floor', () {
    final inputs = sampleInputs()
      ..['pump_current'] = '6'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['phase'] = '3PH';
    final values = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, values, catalog);
    final breaker = bom.firstWhere((line) =>
        line['Category'] == 'MCB' && '${line['Item_Name']}'.contains('3P'));
    expect(breaker['Item_Name'], 'MCB 3P 16A');
  });

  test('DLC CT coil uses 2-pole and HMI CT coil uses 3-pole', () {
    final dlcInputs = sampleInputs()..['num_vfd'] = '0';
    final dlcValues = calculateWorkbookValues(dlcInputs);
    final dlcBom = buildWorkbookBom(dlcInputs, dlcValues, catalog);
    final dlcCt = dlcBom.firstWhere((line) => line['Category'] == 'CT COIL');
    expect(dlcCt['SUB Category Type 1'], '30-02 HOLE');

    final hmiInputs = sampleInputs()..['num_vfd'] = '1';
    final hmiValues = calculateWorkbookValues(hmiInputs);
    final hmiBom = buildWorkbookBom(hmiInputs, hmiValues, catalog);
    final hmiCt = hmiBom.firstWhere((line) => line['Category'] == 'CT COIL');
    expect(hmiCt['SUB Category Type 1'], '60-03 HOLE');
  });

  test('cts model based on current', () {
    final inputs = sampleInputs()
      ..['pump_current'] = '30'
      ..['starter_type'] = 'DOL'
      ..['num_vfd'] = '0';
    final v = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, v, catalog);
    final ctsItems = bom
        .where((it) => '${it['Item_Name']}'.contains('CTS 6U'))
        .toList();
    expect(ctsItems, isNotEmpty);
  });

  test('incomer and busbar formula boundaries', () {
    for (final current in ['63', '64', '100', '101']) {
      for (final app in ['DOMESTIC', 'INDUSTRIAL']) {
        final inputs = sampleInputs()
          ..['pump_current'] = current
          ..['num_pumps'] = '1'
          ..['num_vfd'] = '0'
          ..['panel_application'] = app;
        final values = calculateWorkbookValues(inputs);
        final total = num.tryParse(current)!.toDouble();

        if (total <= 63) {
          expect(values['main_incomer_type'], app == 'DOMESTIC'
              ? 'NOT REQUIRED'
              : 'NOT REQUIRED');
        } else {
          expect(values['main_incomer_type'], app == 'DOMESTIC'
              ? 'THREE POLE MCCB'
              : 'FOUR POLE MCCB');
        }
        expect(values['busbar_required'], total > 100);
      }
    }
  });

  test('wire size boundaries follow workbook ladder', () {
    final cases = <(num current, num? size)>[
      (22, 2.5),
      (23, 4),
      (30, 4),
      (31, 6),
      (44, 6),
      (45, 10),
      (55, 10),
      (56, 16),
      (95, 25),
      (96, 35),
      (500, 300),
      (501, null),
    ];

    for (final c in cases) {
      final size = wireSizeForCurrent(c.$1);
      if (c.$2 == null) {
        expect(size, isNull);
      } else {
        expect(size, c.$2, reason: '${c.$1}A');
      }
    }
  });

  test('CTS model boundaries', () {
    for (final c in [
      (current: 41, model: '6U'),
      (current: 42, model: '10U'),
      (current: 57, model: '10U'),
      (current: 58, model: '16U'),
      (current: 76, model: '16U'),
      (current: 77, model: 'CBB'),
    ]) {
      final inputs = sampleInputs()
        ..['pump_current'] = c.current.toString()
        ..['num_pumps'] = '2'
        ..['num_vfd'] = '0'
        ..['starter_type'] = 'DOL';
      final values = calculateWorkbookValues(inputs);
      final bom = buildWorkbookBom(inputs, values, catalog);
      final terminalNames = bom
          .where((line) => line['Category'] == 'Terminal')
          .map((line) => '${line['Item_Name']}')
          .join(' ');
      if (c.model == 'CBB') {
        expect(terminalNames, isNot(contains('CTS 6U')));
      } else {
        expect(terminalNames, contains(c.model), reason: '${c.current}A');
      }
    }
  });

  test('industrial OLR and SPP follow contactor branch', () {
    for (final starter in ['DOL', 'STARDELTA']) {
      final inputs = sampleInputs()
        ..['pump_current'] = '40'
        ..['num_pumps'] = '3'
        ..['num_vfd'] = '0'
        ..['panel_application'] = 'INDUSTRIAL'
        ..['starter_type'] = starter
        ..['olr_required'] = 'YES';
      final values = calculateWorkbookValues(inputs);
      expect(values['contactor_count'], starter == 'DOL' ? 3 : 9);
      expect(values['olr_count'], 3);
      expect(values['spp_count'], 1);
      expect(values['timer_count'], starter == 'STARDELTA' ? 3 : 0);
    }
  });

  test('OLR YES and automatic selector matrix follows workbook', () {
    for (final olr in ['NO', 'YES', 'AUTOMATIC SELECTOR']) {
      for (final app in ['DOMESTIC', 'INDUSTRIAL']) {
        final inputs = sampleInputs()
          ..['panel_application'] = app
          ..['olr_required'] = olr
          ..['num_pumps'] = '3'
          ..['num_vfd'] = '0'
          ..['starter_type'] = 'DOL';
        final values = calculateWorkbookValues(inputs);
        final required = app == 'INDUSTRIAL' &&
            (olr == 'YES' || olr == 'AUTOMATIC SELECTOR');
        expect(values['olr_count'], required ? 3 : 0,
            reason: 'app=$app olr=$olr');
        expect(values['spp_count'], required ? 1 : 0,
            reason: 'app=$app olr=$olr');
      }
    }

    final hmi = calculateWorkbookValues(sampleInputs()
      ..['num_vfd'] = '1'
      ..['olr_required'] = 'NO');
    expect(hmi['relay_card'], 'HMI RELAY CARD');

    final hmiBom = buildWorkbookBom(
      sampleInputs()
        ..['num_vfd'] = '1'
        ..['olr_required'] = 'NO',
      hmi,
      catalog,
    );
    final relayCard = hmiBom.firstWhere((line) =>
        '${line['Item_Name']}'.contains('RELAY CARD'));
    expect(relayCard['Qty'], 1);
    expect(relayCard['DP'], greaterThan(0));

    final olrInputs = sampleInputs()
      ..['num_pumps'] = '3'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'DOL'
      ..['panel_application'] = 'INDUSTRIAL'
      ..['olr_required'] = 'YES';
    final olrValues = calculateWorkbookValues(olrInputs);
    final olrBom = buildWorkbookBom(olrInputs, olrValues, catalog);
    final olrLine = olrBom.firstWhere((line) => line['Category'] == 'OLR');
    final sppLine = olrBom.firstWhere((line) => line['Category'] == 'SPP');
    expect(olrLine['Qty'], 3);
    expect(olrLine['DP'], greaterThan(0));
    expect(sppLine['Qty'], 1);
    expect(sppLine['DP'], greaterThan(0));
  });

  test('DLC thermal and humidity protection select thermal controller', () {
    for (final thermal in ['NO', 'YES']) {
      for (final humidity in ['NO', 'YES']) {
        final inputs = sampleInputs()
          ..['num_vfd'] = '0'
          ..['thermal_protection'] = thermal
          ..['humidity_protection'] = humidity;
        final values = calculateWorkbookValues(inputs);
        final bom = buildWorkbookBom(inputs, values, catalog);
        final controller = bom.firstWhere((line) => line['Category'] == 'Controller');
        if (thermal == 'YES' || humidity == 'YES') {
          expect(controller['SKU'], '11');
        } else {
          expect(controller['SKU'], '9');
        }
      }
    }

    for (final product in ['DEWATERING']) {
      final inputs = sampleInputs()
        ..['product_type'] = product
        ..['num_vfd'] = '0'
        ..['thermal_protection'] = 'NO'
        ..['humidity_protection'] = 'NO';
      final values = calculateWorkbookValues(inputs);
      final bom = buildWorkbookBom(inputs, values, catalog);
      expect(bom.firstWhere((line) => line['Category'] == 'Controller')['SKU'], '10');
    }
  });

  test('HMI includes door limit switch and tube light, DLC excludes them', () {
    final hmiInputs = sampleInputs()..['num_vfd'] = '1';
    final hmiValues = calculateWorkbookValues(hmiInputs);
    final hmiBom = buildWorkbookBom(hmiInputs, hmiValues, catalog);
    expect(hmiBom.any((line) => '${line['Item_Name']}'.contains('DOOR LIMIT SWITCH')), isTrue);
    expect(hmiBom.any((line) => '${line['Item_Name']}'.contains('TUBE LIGHT')), isTrue);

    final dlcInputs = sampleInputs()..['num_vfd'] = '0';
    final dlcValues = calculateWorkbookValues(dlcInputs);
    final dlcBom = buildWorkbookBom(dlcInputs, dlcValues, catalog);
    expect(dlcBom.any((line) => '${line['Item_Name']}'.contains('DOOR LIMIT SWITCH')), isFalse);
    expect(dlcBom.any((line) => '${line['Item_Name']}'.contains('TUBE LIGHT')), isFalse);
  });

  test('DLC 2-pump 3-HP DOL uses 12A contactor', () {
    final inputs = sampleInputs()
      ..['pump_hp'] = '3'
      ..['pump_current'] = '6'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'DOL';
    final values = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, values, catalog);
    final contactor = bom.firstWhere((line) => line['Category'] == 'CONTACTOR');
    expect(contactor['SKU'], '213');
    expect(contactor['Item_Name'], 'CONTACTOR 1201 M7');
  });

  test('input lugs follow workbook 70/30 single-twin split', () {
    final inputs = sampleInputs()
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'DOL'
      ..['pump_current'] = '6';
    final values = calculateWorkbookValues(inputs);
    final bom = buildWorkbookBom(inputs, values, catalog);
    final lugLines = bom
        .where((line) => '${line['Category']}'.toLowerCase() == 'lugs')
        .toList();
    final lugNames = lugLines.map((line) => '${line['Item_Name']}').toList();
    expect(lugNames.join(','), contains('2.5'), reason: lugNames.join(','));
    final lugSkus = {for (final line in lugLines) '${line['SKU']}': line};
    expect(lugSkus['440']?['Qty'], 11);
    expect(lugSkus['441']?['Qty'], 5);
  });

  test('complete derived-value formula matrix matches workbook', () {
    for (final pump in ['Submersible Pump', 'Vertical Inline Pump', 'Booster Pump', 'Horizontal Pump']) {
      for (final phase in ['3PH', '1PH']) {
        for (final pumpHp in [2.0, 7.5, 10.0, 25.0, 30.0]) {
          for (final pumps in [1, 2, 3, 4, 6]) {
            final inputs = sampleInputs()
              ..['pump_model'] = pump
              ..['phase'] = phase
              ..['pump_hp'] = pumpHp.toString()
              ..['num_pumps'] = pumps
              ..['pump_current'] = ''
              ..['num_vfd'] = '0'
              ..['starter_type'] = 'Automatic Selector';
            final values = calculateWorkbookValues(inputs);

            final factor = ['vertical inline pump', 'horizontal pump', 'booster pump']
                    .contains(pump.toLowerCase())
                ? 1.5
                : 2.0;
            expect(values['individual_pump_current'], pumpHp * factor,
                reason: '$pump $pumpHp HP $pumps pumps $phase');
            expect(values['total_current'], pumpHp * factor * pumps,
                reason: '$pump $pumpHp HP $pumps pumps $phase');

            final starter = pumpHp > 7.5 ? 'STARDELTA' : 'DOL';
            expect(values['starter_type'], starter);
            expect(values['contactor_count'], pumps * (starter == 'STARDELTA' ? 3 : 1));
            expect(values['timer_count'], starter == 'STARDELTA' ? pumps : 0);
            expect(values['output_cts_count'], pumps * (starter == 'DOL' ? 3 : 6));
          }
        }
      }
    }
  });

  test('HMI controller and bypass formula matrix matches workbook', () {
    for (final pumps in [1, 2, 3, 4, 6]) {
      for (final vfds in [1, 2, 3]) {
        if (vfds > pumps) continue;
        if (pumps == 1 && vfds > 1) continue;
        for (final hp in [2.0, 3.0, 4.0, 10.0, 15.0, 25.0, 30.0]) {
          for (final bypass in ['NO', 'YES']) {
            final inputs = sampleInputs()
              ..['pump_hp'] = hp.toString()
              ..['num_pumps'] = pumps
              ..['num_vfd'] = vfds
              ..['starter_type'] = hp > 7.5 ? 'STARDELTA' : 'DOL'
              ..['multivfd_bypass'] = bypass;
            final values = calculateWorkbookValues(inputs);

            expect(values['controller_type'], 'HMI');
            final expectedSku = vfds == 1 && pumps == 1
                ? (hp <= 3 ? '1' : '2')
                : (hp <= 10 ? '3' : hp <= 25 ? '4' : '5');
            expect(hmiControllerSkuFor(
              pumpHp: hp,
              pumpCount: pumps,
              vfdCount: vfds,
            ), expectedSku,
                reason: 'pumps=$pumps vfds=$vfds hp=$hp bypass=$bypass');

            final contactors = vfds > 1 && bypass == 'NO'
                ? 0
                : pumps * (hp > 7.5 ? 5 : 2);
            expect(values['contactor_count'], contactors,
                reason: '$pumps pumps $vfds VFDs $hp HP bypass=$bypass');
            expect(values['fan_count'], vfds == 1 ? 1 : 2);
            expect(values['air_filter_count'], vfds == 1 ? 2 : 4);
          }
        }
      }
    }
  });

  test('HMI bypass and VFD quantities follow workbook branches', () {
    final bypass = calculateWorkbookValues(sampleInputs()
      ..['num_pumps'] = '3'
      ..['num_vfd'] = '3'
      ..['multivfd_bypass'] = 'NO');
    expect(bypass['contactor_count'], 0);

    final direct = calculateWorkbookValues(sampleInputs()
      ..['num_pumps'] = '3'
      ..['num_vfd'] = '1'
      ..['starter_type'] = 'DOL'
      ..['multivfd_bypass'] = 'NO');
    expect(direct['contactor_count'], 6);
  });
}

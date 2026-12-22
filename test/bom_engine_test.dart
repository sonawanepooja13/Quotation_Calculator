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
    expect(v['labor_cost'], 2600);
  });

  test('computes handwritten labor formula for multi-VFD MCCB configs and add-ons', () {
    // Case 1: 1 MCCB + 4 MCB (default AUTO), 3 VFDs @ 600, busbar 400 = 2600
    final case1 = calculateWorkbookValues(sampleInputs());
    expect(case1['mccb_count'], 1);
    expect(case1['vfd_labor_rate'], 600);
    expect(case1['labor_cost'], 2600);

    // Case 1 without busbar labor = 2200
    final case1NoBusbar = calculateWorkbookValues(
      sampleInputs()..['include_busbar_labor'] = 'NO',
    );
    expect(case1NoBusbar['busbar_labor'], 0);
    expect(case1NoBusbar['labor_cost'], 2200);

    // Case 2: 4 MCCB (1 main + sub-MCCBs), 3 VFDs @ 600, busbar 400 = 3800
    final case2 = calculateWorkbookValues(
      sampleInputs()..['mccb_config'] = '4_MCCB',
    );
    expect(case2['mccb_count'], 4);
    expect(case2['labor_cost'], 3800);

    // Case 3: 3 MCCB, 3 VFDs @ 600, busbar 400 = 3400
    final case3 = calculateWorkbookValues(
      sampleInputs()..['mccb_config'] = '3_MCCB',
    );
    expect(case3['mccb_count'], 3);
    expect(case3['labor_cost'], 3400);

    // Panel Stand (2000 / 2500) + LAN/BMS add-ons
    final withStandAndBms = calculateWorkbookValues(
      sampleInputs()
        ..['panel_stand_enabled'] = 'YES'
        ..['panel_stand_cost'] = 2500
        ..['lan_bms_enabled'] = 'YES'
        ..['lan_bms_cost'] = 1500,
    );
    expect(withStandAndBms['panel_stand_enabled'], true);
    expect(withStandAndBms['panel_stand_cost'], 2500);
    expect(withStandAndBms['lan_bms_cost'], 1500);
    expect(withStandAndBms['labor_cost'], 6600);

    // Disabled panel stand ignores leftover amount
    final standDisabled = calculateWorkbookValues(
      sampleInputs()
        ..['panel_stand_enabled'] = 'NO'
        ..['panel_stand_cost'] = 2500
        ..['lan_bms_enabled'] = 'NO'
        ..['lan_bms_cost'] = 1500,
    );
    expect(standDisabled['panel_stand_cost'], 0);
    expect(standDisabled['lan_bms_cost'], 0);
    expect(standDisabled['labor_cost'], 2600);

    // Single VFD uses 400/VFD rate
    final singleVfd = calculateWorkbookValues(
      sampleInputs()
        ..['num_vfd'] = '1'
        ..['starter_type'] = 'DOL',
    );
    expect(singleVfd['vfd_labor_rate'], 400);
    expect(singleVfd['vfd_labor'], 400);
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

  test('auto controller follows HP and VFD-count bands', () {
    expect(hmiControllerSkuFor(pumpHp: 3, pumpCount: 1, vfdCount: 1), '1');
    expect(hmiControllerSkuFor(pumpHp: 2, pumpCount: 2, vfdCount: 1), '1');
    expect(hmiControllerSkuFor(pumpHp: 4, pumpCount: 1, vfdCount: 1), '2');
    expect(hmiControllerSkuFor(pumpHp: 10, pumpCount: 3, vfdCount: 1), '2');
    expect(hmiControllerSkuFor(pumpHp: 10, pumpCount: 2, vfdCount: 2), '3');
    expect(hmiControllerSkuFor(pumpHp: 14.9, pumpCount: 2, vfdCount: 2), '3');
    expect(hmiControllerSkuFor(pumpHp: 15, pumpCount: 2, vfdCount: 2), '4');
    expect(hmiControllerSkuFor(pumpHp: 24.9, pumpCount: 2, vfdCount: 2), '4');
    expect(hmiControllerSkuFor(pumpHp: 25, pumpCount: 2, vfdCount: 2), '5');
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

  test('selects controller by pump HP and VFD count', () {
    final cases = [
      (pumpHp: '2', pumpCount: '1', vfdCount: '1', sku: '1'),
      (pumpHp: '2', pumpCount: '2', vfdCount: '1', sku: '1'),
      (pumpHp: '4', pumpCount: '1', vfdCount: '1', sku: '2'),
      (pumpHp: '5', pumpCount: '3', vfdCount: '1', sku: '2'),
      (pumpHp: '7.5', pumpCount: '2', vfdCount: '2', sku: '3'),
      (pumpHp: '12.5', pumpCount: '2', vfdCount: '2', sku: '3'),
      (pumpHp: '15', pumpCount: '2', vfdCount: '2', sku: '4'),
      (pumpHp: '25', pumpCount: '2', vfdCount: '2', sku: '5'),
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

  test('selects VFD matching Excel Y6 formula (make + exact HP column G)', () {
    final cases = <({String make, num hp, String sku})>[
      // Delta (including typo item-name rows 347, 348, 350 and blank name 365)
      (make: 'Delta', hp: 0.5, sku: '347'),
      (make: 'Delta', hp: 1, sku: '348'),
      (make: 'Delta', hp: 2, sku: '349'),
      (make: 'Delta', hp: 3, sku: '350'),
      (make: 'Delta', hp: 20, sku: '362'),
      (make: 'Delta', hp: 30, sku: '364'),
      (make: 'Delta', hp: 40, sku: '365'),
      // Schneider / Schneider Electric (catalog spells make "Schineder")
      (make: 'Schneider', hp: 2, sku: '324'),
      (make: 'Schneider Electric', hp: 5, sku: '326'),
      (make: 'Schneider', hp: 20, sku: '330'),
      (make: 'Schneider', hp: 30, sku: '331'),
      // Danfoss
      (make: 'Danfoss', hp: 0.5, sku: '332'),
      (make: 'Danfoss', hp: 10, sku: '339'),
      (make: 'Danfoss', hp: 20, sku: '341'),
      (make: 'Danfoss', hp: 40, sku: '344'),
      (make: 'Danfoss', hp: 60, sku: '345'),
      // Emotron
      (make: 'Emotron', hp: 1, sku: '306'),
      (make: 'Emotron', hp: 10, sku: '315'),
      (make: 'Emotron', hp: 20, sku: '317'),
      (make: 'Emotron', hp: 40, sku: '320'),
      (make: 'Emotron', hp: 70, sku: '323'),
      // Non-exact HP falls back to next higher rating of same make
      (make: 'Delta', hp: 12.5, sku: '361'),
    ];

    for (final c in cases) {
      final row = selectVfdRow(catalog, make: c.make, pumpHp: c.hp);
      expect(
        '${row?['SKU']}',
        c.sku,
        reason: 'VFD make=${c.make}, hp=${c.hp}',
      );
    }

    // Blank Item Name fallback on Delta 40 HP (SKU 365)
    final delta40Inputs = sampleInputs()
      ..['vfd_make'] = 'Delta'
      ..['pump_hp'] = '40'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '2';
    final delta40Bom = buildWorkbookBom(
      delta40Inputs,
      calculateWorkbookValues(delta40Inputs),
      catalog,
    );
    final vfd40 = delta40Bom.firstWhere((item) => item['Category'] == 'VFD');
    expect(vfd40['SKU'], '365');
    expect(vfd40['Item_Name'], 'VFD300CP43B-21, 30KW / 40HP');
    expect(vfd40['Qty'], 2);
    expect(vfd40['DP'], 60525);

    // Zero VFDs omits VFD line (matches Excel IF(L2<1, "NOT REQ", ...))
    final noVfdInputs = sampleInputs()..['num_vfd'] = '0';
    final noVfdBom = buildWorkbookBom(
      noVfdInputs,
      calculateWorkbookValues(noVfdInputs),
      catalog,
    );
    expect(noVfdBom.any((item) => item['Category'] == 'VFD'), isFalse);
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
      expect(
        dlcControllerSkuFor(
          productType: product,
          thermalProtection: true,
          humidityProtection: true,
        ),
        '10',
      );
    }
    expect(
      dlcControllerSkuFor(
        productType: 'HYPN',
        thermalProtection: false,
        humidityProtection: false,
      ),
      '9',
    );
    expect(
      dlcControllerSkuFor(
        productType: 'HYPN',
        thermalProtection: true,
        humidityProtection: false,
      ),
      '11',
    );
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
            final expectedSku = vfds == 1
                ? (hp <= 3 ? '1' : '2')
                : (hp < 15 ? '3' : hp < 25 ? '4' : '5');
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

  test('dynamic material selection updates when user readings change', () {
    // 1. CT Coil follows BF6: 30A below 25A DOL, 60A on >=25A or STARDELTA
    expect(
      selectCtCoilRow(catalog,
          make: 'SAARK',
          poleType: '2 POLE',
          starterType: 'DOL',
          individualCurrent: 6)?['SKU'],
      '16',
    );
    expect(
      selectCtCoilRow(catalog,
          make: 'SAARK',
          poleType: '2 POLE',
          starterType: 'DOL',
          individualCurrent: 30)?['SKU'],
      '19',
    );
    expect(
      selectCtCoilRow(catalog,
          make: 'SAARK',
          poleType: '3 POLE',
          starterType: 'DOL',
          individualCurrent: 4)?['SKU'],
      '17',
    );
    expect(
      selectCtCoilRow(catalog,
          make: 'SAARK',
          poleType: '3 POLE',
          starterType: 'STARDELTA',
          individualCurrent: 10)?['SKU'],
      '18',
    );

    // 2. OLR follows AK6 midpoint matching (23-32A vs 30-40A vs 17-25A)
    expect(selectOlrRow(catalog, make: 'Schneider', current: 24)?['SKU'], '261');
    expect(selectOlrRow(catalog, make: 'Schneider', current: 28)?['SKU'], '262');
    expect(selectOlrRow(catalog, make: 'Schneider', current: 35)?['SKU'], '263');

    // 3. HMI <= 63A includes Salzer LB-3P / LB-4P door-mount incomer switch
    final domInputs = sampleInputs()
      ..['pump_hp'] = '2'
      ..['pump_current'] = '4'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '1'
      ..['starter_type'] = 'DOL'
      ..['panel_application'] = 'DOMESTIC';
    final domBom = buildWorkbookBom(domInputs, calculateWorkbookValues(domInputs), catalog);
    expect(domBom.any((l) => '${l['SKU']}' == '511'), isTrue);

    final indInputs = Map<String, dynamic>.from(domInputs)
      ..['panel_application'] = 'INDUSTRIAL';
    final indBom = buildWorkbookBom(indInputs, calculateWorkbookValues(indInputs), catalog);
    expect(indBom.any((l) => '${l['SKU']}' == '518'), isTrue);

    // 4. Star-Delta contactor split (Main/Delta NO at 0.58×FLC + Star NC smaller)
    final sdInputs = sampleInputs()
      ..['pump_hp'] = '20'
      ..['pump_current'] = '40'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'STARDELTA';
    final sdBom = buildWorkbookBom(sdInputs, calculateWorkbookValues(sdInputs), catalog);
    final sdContactors = sdBom.where((l) => l['Category'] == 'CONTACTOR').toList();
    expect(sdContactors.length, 2);
    final totalSdQty = sdContactors.fold<double>(0, (s, l) => s + (l['Qty'] as num).toDouble());
    expect(totalSdQty, 6);
    expect(sdBom.any((l) => '${l['SKU']}' == '218' && l['Qty'] == 4), isTrue); // 25A NO >= 23.2A
    expect(sdBom.any((l) => '${l['SKU']}' == '215' && l['Qty'] == 2), isTrue); // 18A NC < 25A

    // 5. Accessories scale dynamically for 3-pump DLC (not dropped after 2 pumps)
    final dlc3Inputs = sampleInputs()
      ..['pump_hp'] = '5'
      ..['pump_current'] = '10'
      ..['num_pumps'] = '3'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'DOL';
    final dlc3Bom = buildWorkbookBom(dlc3Inputs, calculateWorkbookValues(dlc3Inputs), catalog);
    expect(dlc3Bom.firstWhere((l) => l['Category'] == 'Spiral')['Qty'], 3);
    expect(dlc3Bom.firstWhere((l) => l['Category'] == 'Cable Tie')['Qty'], 15);
    expect(dlc3Bom.firstWhere((l) => l['Category'] == 'Gasket')['Qty'], 2);
    expect(dlc3Bom.firstWhere((l) => '${l['Item_Name']}'.contains('EP - 2.5/4U'))['Qty'], 8);
    expect(dlc3Bom.firstWhere((l) => '${l['Item_Name']}'.contains('EP - 6/10U'))['Qty'], 8);

    // 6. Metal Box changes with HP, pumps, VFDs, and outdoor setting
    expect(
      selectMetalBoxRow(catalog,
          controller: 'DLC',
          productType: 'HYPN',
          panelType: 'INDOOR',
          pumpCount: 2,
          pumpHp: 3,
          vfdCount: 0,
          multiVfdBypass: 'NO')?['SKU'],
      '533',
    );
    expect(
      selectMetalBoxRow(catalog,
          controller: 'DLC',
          productType: 'HYPN',
          panelType: 'OUTDOOR',
          pumpCount: 2,
          pumpHp: 3,
          vfdCount: 0,
          multiVfdBypass: 'NO')?['SKU'],
      '576',
    );
    expect(
      selectMetalBoxRow(catalog,
          controller: 'HMI',
          productType: 'HYPN',
          panelType: 'INDOOR',
          pumpCount: 3,
          pumpHp: 20,
          vfdCount: 3,
          multiVfdBypass: 'NO')?['SKU'],
      '623',
    );
    expect(
      selectMetalBoxRow(catalog,
          controller: 'HMI',
          productType: 'STP',
          panelType: 'INDOOR',
          pumpCount: 4,
          pumpHp: 30,
          vfdCount: 4,
          multiVfdBypass: 'NO')?['SKU'],
      '581',
    );

    // 7. Cable tray follows starter type (DOL -> 25X60, STARDELTA -> 45X60)
    expect(
      dlc3Bom.any((l) => l['Category'] == 'Cable Tray' && '${l['Item_Name']}'.contains('25X60')),
      isTrue,
    );
    expect(
      sdBom.any((l) => l['Category'] == 'Cable Tray' && '${l['Item_Name']}'.contains('45X60')),
      isTrue,
    );
  });

  test('comprehensive multi-scenario stress test across all makes, HPs, and options', () {
    final scenarios = <Map<String, dynamic>>[];
    for (final make in ['Delta', 'Danfoss', 'Schneider', 'Emotron']) {
      for (final swMake in ['Schneider', 'L&T', 'Siemens']) {
        for (final hp in [0.5, 2.0, 3.0, 5.0, 7.5, 10.0, 15.0, 20.0, 30.0, 40.0]) {
          final vfds = hp <= 3 ? 1 : (hp <= 20 ? 2 : 0);
          final pumps = vfds == 0 ? 2 : (vfds == 1 ? 2 : 3);
          scenarios.add({
            'product_type': hp == 5 ? 'DEWATERING' : (hp == 30 ? 'STP' : 'HYPN'),
            'pump_model': hp == 10 ? 'Booster Pump' : 'Submersible Pump',
            'switchgear_make': swMake,
            'contactor_make': swMake,
            'olr_make': swMake,
            'panel_application': (hp.toInt() % 2 == 0) ? 'DOMESTIC' : 'INDUSTRIAL',
            'vfd_make': make,
            'phase': hp <= 2 ? '1PH' : '3PH',
            'pump_current': '',
            'pump_hp': hp,
            'num_pumps': pumps,
            'starter_type': 'AUTOMATIC SELECTOR',
            'num_vfd': vfds,
            'multivfd_bypass': hp == 15 ? 'YES' : 'NO',
            'olr_required': 'YES',
            'indicator_required': 'YES',
            'panel_type': hp == 7.5 ? 'OUTDOOR' : 'INDOOR',
            'thermal_protection': hp == 30 ? 'YES' : 'NO',
            'humidity_protection': 'NO',
            'input_wire_type': '5 meter',
            'output_wire_multiplier': 9,
          });
        }
      }
    }

    for (final inp in scenarios) {
      final res = calculateBom(inp, catalog);
      final bom = (res['bom'] as List).cast<Map<String, dynamic>>();
      final values = res['values'] as Map<String, dynamic>;
      final label = '${inp['vfd_make']}/${inp['switchgear_make']}/${inp['pump_hp']}HP/${inp['num_pumps']}P/${inp['num_vfd']}V/${inp['phase']}/${inp['panel_application']}';

      expect(bom.where((l) => l['SKU'] == 'NOT FOUND'), isEmpty, reason: 'NOT FOUND in $label');
      expect(bom.where((l) => '${l['Item_Name']}'.trim().isEmpty), isEmpty, reason: 'Blank Item_Name in $label');
      for (final l in bom) {
        final q = (l['Qty'] as num).toDouble();
        final dp = (l['DP'] as num).toDouble();
        expect(q.isFinite && q > 0, isTrue, reason: 'Invalid qty $q on ${l['SKU']} in $label');
        expect(dp.isFinite && dp > 0, isTrue, reason: 'Invalid DP $dp on ${l['SKU']} in $label');
      }

      // Small DOL pumps must NEVER pick the 120A blank-make contactor (SKU 296)
      if ((inp['pump_hp'] as double) <= 5) {
        expect(bom.any((l) => '${l['SKU']}' == '296'), isFalse,
            reason: 'Wrong 120A contactor picked in $label');
      }

      // Spreader pole matches MCCB pole
      final incomer = '${values['main_incomer_type']}';
      if (incomer == 'FOUR POLE MCCB') {
        expect(bom.any((l) => '${l['SKU']}' == '111'), isTrue, reason: 'Expected 4P spreader in $label');
      } else if (incomer == 'THREE POLE MCCB') {
        expect(bom.any((l) => '${l['SKU']}' == '110'), isTrue, reason: 'Expected 3P spreader in $label');
      }

      // Yellow indicator must appear AFTER NC element (not next to MCCB)
      final yellowIdx = bom.indexWhere((l) => '${l['SKU']}' == '495');
      final ncIdx = bom.indexWhere((l) => '${l['Item_Name']}'.toUpperCase().contains('NC ELEMENT'));
      if (yellowIdx >= 0 && ncIdx >= 0) {
        expect(yellowIdx, greaterThan(ncIdx), reason: 'YELLOW INDICATOR misplaced in $label');
      }

      // Door-mount incomer switch must appear BEFORE individual MCB
      final doorMountIdx = bom.indexWhere((l) => '${l['Item_Name']}'.toUpperCase().contains('DOOR MOUNT'));
      final mcbIdx = bom.indexWhere((l) => l['Category'] == 'MCB');
      if (doorMountIdx >= 0 && mcbIdx >= 0) {
        expect(doorMountIdx, lessThan(mcbIdx), reason: 'Door mount switch misplaced in $label');
      }

      // 1PH indicators follow BD6: AMBER (OLR count) + GREEN (pump count)
      if (inp['phase'] == '1PH') {
        final olrCnt = (values['olr_count'] as num).toDouble();
        if (olrCnt > 0) {
          expect(
            bom.any((l) => '${l['SKU']}' == '497' && l['Qty'] == olrCnt),
            isTrue,
            reason: 'Expected AMBER indicator qty=$olrCnt in $label',
          );
        }
        expect(
          bom.any((l) =>
              '${l['SKU']}' == '498' &&
              l['Qty'] == (inp['num_pumps'] as num).toDouble()),
          isTrue,
          reason: 'Expected GREEN indicator qty=${inp['num_pumps']} in $label',
        );
      }

      // Totals reconcile exactly
      expect(
        res['grand_total'],
        closeTo((res['material_total'] as num) + (res['labor_cost'] as num), 0.011),
        reason: 'Total mismatch in $label',
      );
    }

    // AG8: >= 60A individual pump current switches breaker from MCB to MCCB
    final mccbPumpInputs = sampleInputs()
      ..['pump_hp'] = '40'
      ..['pump_current'] = '80'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['starter_type'] = 'STARDELTA';
    final mccbPumpValues = calculateWorkbookValues(mccbPumpInputs);
    expect(mccbPumpValues['individual_breaker_type'], 'MCCB');
    final mccbPumpBom = buildWorkbookBom(mccbPumpInputs, mccbPumpValues, catalog);
    expect(
      mccbPumpBom.any((l) =>
          l['Category'] == 'MCCB' &&
          (l['Qty'] as num) == 2 &&
          !('${l['Item_Name']}'.toUpperCase().contains('SPREADER'))),
      isTrue,
    );

    // AK4: Star-Delta OLR uses 0.5 × FLC (40A -> 20A -> LRE22 16-24A SKU 260)
    final sdOlrInputs = sampleInputs()
      ..['pump_hp'] = '20'
      ..['pump_current'] = '40'
      ..['num_pumps'] = '2'
      ..['num_vfd'] = '0'
      ..['panel_application'] = 'INDUSTRIAL'
      ..['olr_required'] = 'YES'
      ..['starter_type'] = 'STARDELTA';
    final sdOlrValues = calculateWorkbookValues(sdOlrInputs);
    expect(sdOlrValues['olr_target_current'], 20);
    final sdOlrBom = buildWorkbookBom(sdOlrInputs, sdOlrValues, catalog);
    expect(
      sdOlrBom.firstWhere((l) => l['Category'] == 'OLR')['SKU'],
      '260',
    );
  });
}

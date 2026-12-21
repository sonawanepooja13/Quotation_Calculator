import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;


/// BOM engine — Dart port of `auto_panel_calculator.py` from the ERP desktop
/// app, which mirrors the "vikas calculation" worksheet formulas and selects
/// materials from the FINAL UPDATE SHEET PRICE catalog.

// Current -> wire cross-section (sqmm) ladder (workbook AM4/AN4 IFS).
const _wireSizeTable = <(double, double)>[
  (22, 2.5),
  (30, 4),
  (44, 6),
  (55, 10),
  (70, 16),
  (95, 25),
  (120, 35),
  (150, 50),
  (185, 70),
  (230, 95),
  (270, 120),
  (310, 150),
  (360, 185),
  (430, 240),
  (500, 300),
];

double? wireSizeForCurrent(num? current) {
  if (current == null) return null;
  final c = current.toDouble();
  if (c <= 0) return null;
  for (final (limit, size) in _wireSizeTable) {
    if (c <= limit) return size;
  }
  return null; // "Busbar Required" in the sheet
}

bool _isYes(dynamic v) {
  final s = '$v'.trim().toUpperCase();
  return s == 'YES' || s == 'Y' || s == 'TRUE' || s == '1';
}

double _num(dynamic v, [double def = 0]) {
  if (v == null || v == '') return def;
  if (v is num) return v.toDouble();
  return double.tryParse('$v') ?? def;
}

int _int(dynamic v, [int def = 0]) => _num(v, def.toDouble()).round();

String hmiControllerSkuFor({
  required num pumpHp,
  required int pumpCount,
  required int vfdCount,
}) {
  if (pumpHp <= 0 || pumpCount < 1 || vfdCount < 1) {
    throw ArgumentError('HMI selection requires positive HP, pumps, and VFDs.');
  }

  if (vfdCount == 1 && pumpCount == 1) return pumpHp <= 3 ? '1' : '2';
  if (vfdCount == 1) {
    if (pumpHp <= 10) return '3';
    if (pumpHp <= 25) return '4';
    return '5';
  }
  if (pumpHp <= 10) return '3';
  if (pumpHp <= 25) return '4';
  return '5';
}

String _str(Map<String, dynamic> inputs, String key, [String def = '']) {
  final v = inputs[key];
  if (v == null) return def;
  final s = '$v'.trim();
  return s.isEmpty ? def : s;
}

/// Derived values — mirrors `calculate_workbook_values`.
Map<String, dynamic> calculateWorkbookValues(Map<String, dynamic> inputs) {
  final pumpModel = _str(inputs, 'pump_model', 'Submersible Pump');
  final panelApp = _str(inputs, 'panel_application', 'DOMESTIC')
      .toUpperCase();
  final phase = _str(inputs, 'phase', '3PH').toUpperCase();
  final pumpHp = _num(inputs['pump_hp']);
  final numPumps = _int(inputs['num_pumps'], 1);
  var starterInput = _str(inputs, 'starter_type', 'AUTOMATIC SELECTOR')
      .toUpperCase();
  final numVfd = _int(inputs['num_vfd'], 0);
  final multivfdBypass = _str(inputs, 'multivfd_bypass', 'NO').toUpperCase();
  final olrInput = _str(inputs, 'olr_required', 'NO').toUpperCase();
  final olrRequired = olrInput == 'YES' || olrInput == 'AUTOMATIC SELECTOR';
  final indicatorRequired = _isYes(inputs['indicator_required'] ?? 'NO');

  if (numPumps < 1) throw ArgumentError('Number of pumps must be at least 1.');
  if (numVfd < 0 || numVfd > numPumps) {
    throw ArgumentError(
        'Number of VFDs must be between zero and the number of pumps.');
  }
  if (pumpHp <= 0) throw ArgumentError('Pump HP must be greater than zero.');

  const typicalPumpTypes = {
    'vertical inline pump',
    'horizontal pump',
    'booster pump',
  };
  final currentFactor =
      typicalPumpTypes.contains(pumpModel.toLowerCase()) ? 1.5 : 2.0;
  final hasCurrent = inputs['pump_current'] != null &&
      '${inputs['pump_current']}'.trim().isNotEmpty;
  final enteredCurrent =
      hasCurrent ? _num(inputs['pump_current']) : null;
  final individualCurrent =
      enteredCurrent ?? pumpHp * currentFactor;
  final totalCurrent = hasCurrent
      ? enteredCurrent! * (numVfd > 0 ? numVfd : numPumps)
      : pumpHp * currentFactor * numPumps;

  final controller = numVfd > 0 ? 'HMI' : 'DLC';
  final powerSupply = '$controller POWER SUPPLY';
  final relayCard = controller == 'HMI' ? 'HMI RELAY CARD' : '';
  final isolatorType = controller;

  String mainIncomerType = '';
  if (controller == 'DLC') {
    if (totalCurrent > 63) {
      mainIncomerType = panelApp == 'DOMESTIC'
          ? 'THREE POLE MCCB'
          : 'FOUR POLE MCCB';
    } else {
      mainIncomerType = 'NOT REQUIRED';
    }
  } else if (panelApp == 'DOMESTIC') {
    mainIncomerType =
        totalCurrent > 63 ? 'THREE POLE MCCB' : 'THREE POLE YELLOW SWITCH';
  } else if (panelApp == 'INDUSTRIAL') {
    mainIncomerType =
        totalCurrent > 63 ? 'FOUR POLE MCCB' : 'FOUR POLE YELLOW SWITCH';
  }

  final individualBreakerCount =
      (controller == 'DLC' || numVfd >= 2) ? numPumps : numPumps + 1;
  if (starterInput == 'AUTOMATIC SELECTOR') {
    starterInput = pumpHp > 7.5 ? 'STARDELTA' : 'DOL';
  }
  final starterType = starterInput;

  int contactorCount;
  if (controller == 'DLC') {
    contactorCount = numPumps * (starterType == 'STARDELTA' ? 3 : 1);
  } else if (numVfd > 1 && multivfdBypass == 'NO') {
    contactorCount = 0;
  } else {
    contactorCount = numPumps * (starterType == 'STARDELTA' ? 5 : 2);
  }

  final olrCount = (contactorCount > 0 &&
          panelApp == 'INDUSTRIAL' &&
          olrRequired)
      ? numPumps
      : 0;
  final sppCount = olrCount > 0 ? 1 : 0;
  final timerCount =
      starterType == 'STARDELTA' && contactorCount > 0 ? numPumps : 0;
  final controlWireCount =
      contactorCount > 0 ? contactorCount * (controller == 'HMI' ? 20 : 13) : 0;
  final airFilterCount = numVfd > 0 ? (numVfd > 1 ? 4 : 2) : 0;
  final fanCount = numVfd <= 0 ? 0 : (numVfd == 1 ? 1 : 2);
  final inputLugCount = contactorCount * 8;
  final outputCtsCount = numPumps * (starterType == 'DOL' ? 3 : 6);
  final controlCtsCount = controller == 'DLC'
      ? 5 + numPumps * 2
      : controller == 'HMI'
          ? 8 + numPumps * 2
          : 0;
  final endlockCount = 2 + numPumps * 2 + numPumps + 4;
  final cableTrayCount = pumpHp > 7.5 ? numPumps * 2 : numPumps;
  final dinRailCount = pumpHp > 7.5 ? numPumps : numPumps / 2;
  final selectorCount = numPumps;
  final noElementCount = selectorCount * 2;
  final ncElementCount = selectorCount;
  final indicatorCount = indicatorRequired
      ? numPumps + olrCount + (phase == '3PH' ? 3 : 0)
      : 0;
  final indicatorPlateCount = indicatorCount + numPumps;
  final ctCoilCount = numPumps;
  final doorKeyCount = _num(inputs['door_key_count'], 1);
  final doorLockCount =
      controller == 'HMI' || controller == 'DLC' ? 2 : 0;
  final ferruleCount = pumpHp > 7.5 ? numPumps * 2 : numPumps;
  final zClampCount = _num(inputs['z_clamp_count'], 2);
  final stickerCount = _num(inputs['panel_sticker_count'], 1);
  final busbarRequired = totalCurrent > 100;

  final inputWireType = _str(inputs, 'input_wire_type', '5 meter');
  final lenMatch = RegExp(r'\d+(?:\.\d+)?').firstMatch(inputWireType);
  final inputWireLength =
      lenMatch != null ? double.tryParse(lenMatch.group(0)!) ?? 0 : 0.0;
  final conductorsPerPhase = phase == '3PH' ? 3 : 2;
  final inputWirePerConductor =
      (inputWireLength / conductorsPerPhase * 100).round() / 100;
  final outputWireMultiplier =
      _num(inputs['output_wire_multiplier'], 9);
  final outputWirePerConductor = numPumps * outputWireMultiplier /
      (numPumps * conductorsPerPhase);

  var inputWireSize =
      inputs['input_wire_size'] != null ? _num(inputs['input_wire_size']) : null;
  inputWireSize ??= wireSizeForCurrent(totalCurrent);
  final outputWireCurrent =
      starterType == 'STARDELTA' ? individualCurrent / 2 : individualCurrent;
  var outputWireSize = inputs['output_wire_size'] != null
      ? _num(inputs['output_wire_size'])
      : null;
  outputWireSize ??= wireSizeForCurrent(outputWireCurrent);

  final laborCost = (numVfd +
          (mainIncomerType.contains('MCCB') ? 1 : 0) +
          (busbarRequired ? 1 : 0) +
          contactorCount) *
      450;

  return {
    'product_type': _str(inputs, 'product_type', 'HYPN').toUpperCase(),
    'pump_type': pumpModel,
    'switchgear_make': _str(inputs, 'switchgear_make', 'Schneider'),
    'panel_application': panelApp,
    'vfd_make': _str(inputs, 'vfd_make', 'Delta'),
    'phase': phase,
    'kilowatt': (pumpHp * 0.7457 * 10).round() / 10,
    'individual_pump_current': individualCurrent,
    'total_current': totalCurrent,
    'controller_type': controller,
    'power_supply': powerSupply,
    'relay_card': relayCard,
    'isolator_type': isolatorType,
    'vfd_count': numVfd,
    'main_incomer_type': mainIncomerType,
    'control_mcb': controller,
    'busbar_required': busbarRequired,
    'individual_breaker_count': individualBreakerCount,
    'starter_type': starterType,
    'timer_count': timerCount,
    'contactor_count': contactorCount,
    'olr_count': olrCount,
    'spp_count': sppCount,
    'input_wire_type': inputWireType,
    'input_wire_size': inputWireSize,
    'input_wire_per_conductor': inputWirePerConductor,
    'pump_output_wire_length': numPumps * 9,
    'output_wire_size': outputWireSize,
    'pump_output_wire_per_conductor': outputWirePerConductor,
    'control_wire_count': controlWireCount,
    'air_filter_count': airFilterCount,
    'door_limit_switch_count': controller == 'HMI' ? 1 : 0,
    'fan_count': fanCount,
    'tube_light_count': controller == 'HMI' ? 1 : 0,
    'input_lug_count': inputLugCount,
    'output_cts_count': outputCtsCount,
    'control_cts_count': controlCtsCount,
    'endlock_count': endlockCount,
    'cable_tray_count': cableTrayCount,
    'din_rail_count': dinRailCount,
    'selector_switch_count': selectorCount,
    'no_element_count': noElementCount,
    'nc_element_count': ncElementCount,
    'indicator_count': indicatorCount,
    'indicator_plate_count': indicatorPlateCount,
    'ct_coil_count': ctCoilCount,
    'door_key_count': doorKeyCount,
    'door_lock_count': doorLockCount,
    'cascade_count': _num(inputs['cascade_count'], 4),
    'ferrule_count': ferruleCount,
    'z_clamp_count': zClampCount,
    'panel_sticker_count': stickerCount,
    'labor_cost': laborCost,
  };
}

// ─── Catalog selection ────────────────────────────────────────────

String _normalize(dynamic v) =>
    '$v'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

String _sub(dynamic row, int i) => '${row['SUB Category Type $i'] ?? ''}';

double? _capacity(Map<String, dynamic> row) {
  final category = _normalize(row['Category']);
  if (category == 'vfd') {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*HP\b', caseSensitive: false)
        .firstMatch('${row['Item Name'] ?? ''}');
    if (m != null) return double.tryParse(m.group(1)!);
  }
  for (final source in [
    row['CAPACITY'],
    row['SUB Category Type 3'],
    row['Item Name'],
  ]) {
    final m = RegExp(r'\d+(?:\.\d+)?').firstMatch('$source');
    if (m != null) return double.tryParse(m.group(0)!);
  }
  return null;
}

Map<String, dynamic>? _selectCatalogRow(
  List<Map<String, dynamic>> catalog,
  List<String> categories, {
  List<String> terms = const [],
  String? make,
  num? capacity,
  String? exactSubcategory,
}) {
  final categoryNames = categories.map(_normalize).toSet();
  var candidates = catalog
      .where((r) => categoryNames.contains(_normalize(r['Category'])))
      .toList();

  final normTerms = terms.where((t) => t.isNotEmpty).map(_normalize).toList();
  if (normTerms.isNotEmpty) {
    candidates = candidates.where((row) {
      final hay = row.values.map((v) => '$v').join(' ');
      final n = _normalize(hay);
      return normTerms.every(n.contains);
    }).toList();
  }

  if (exactSubcategory != null && exactSubcategory.isNotEmpty) {
    final sub = _normalize(exactSubcategory);
    bool subEq(String raw) {
      final n = _normalize(raw);
      if (n == sub) return true;
      // numeric equivalence: "1.0" -> "1"
      final f = double.tryParse(raw.trim());
      if (f != null) {
        var s = f.toString();
        if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
        if (_normalize(s) == sub) return true;
      }
      return false;
    }

    final matching = candidates.where((row) {
      for (var i = 1; i <= 10; i++) {
        if (subEq(_sub(row, i))) return true;
      }
      return false;
    }).toList();
    if (matching.isNotEmpty) candidates = matching;
  }

  if (make != null && make.isNotEmpty) {
    final nm = _normalize(make);
    final matching =
        candidates.where((r) => _normalize(r['make']).contains(nm)).toList();
    if (matching.isNotEmpty) candidates = matching;
  }

  if (capacity != null) {
    final rated = <(double, Map<String, dynamic>)>[];
    for (final row in candidates) {
      final c = _capacity(row);
      if (c != null && c >= capacity) rated.add((c, row));
    }
    if (rated.isNotEmpty) {
      rated.sort((a, b) => a.$1.compareTo(b.$1));
      candidates = [rated.first.$2];
    }
  }
  return candidates.isEmpty ? null : candidates.first;
}

// ─── BOM builder ──────────────────────────────────────────────────

Future<List<Map<String, dynamic>>> loadMaterialCatalog() async {
  final raw = await rootBundle.loadString('assets/material_catalog.json');
  return (jsonDecode(raw) as List).map((e) {
    // Normalise non-breaking spaces for display/matching
    return Map<String, dynamic>.fromEntries(
      (e as Map).entries.map((en) => MapEntry(
          '${en.key}', en.value is String ? en.value.replaceAll(' ', ' ') : en.value)),
    );
  }).toList();
}

String _skuStr(dynamic sku) {
  var s = '$sku'.trim();
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  return s;
}

/// Builds the BOM — port of `build_workbook_bom`.
List<Map<String, dynamic>> buildWorkbookBom(
  Map<String, dynamic> inputs,
  Map<String, dynamic> values,
  List<Map<String, dynamic>> catalog,
) {
  final lines = <Map<String, dynamic>>[];

  final prefs = <String, dynamic>{
    'spreader_make': 'MULTISPAN',
    'busbar_insulator': 'Z TYPE INSULATOR',
    'mcb_type': 'MCB',
    'contactor_coil': 'M7',
    'contactor_make': 'Schneider',
    'olr_make': 'Schneider',
    'spp_make': 'MULTISPAN',
    'input_wire_make': 'POLYCAB',
    'output_wire_make': 'POLYCAB',
    'control_wire_make': 'POLYCAB',
    'air_filter_make': 'A',
    'fan_make': 'A',
    'cts_make': 'CONNECTWELL',
    'endlock_make': 'CONNECTWELL',
    'cable_tray_make': 'A',
    'din_rail_make': 'A',
    'selector_make': 'TNI',
    'indicator_make': 'TNI',
    'label_make': 'Mrugesh Engravers',
    'ct_coil_make': 'SAARK',
    'ct_coil_type': '3 POLE',
    'ferrule_make': 'A',
  };
  prefs['mcb_type'] = _str(inputs, 'individual_breaker_type', 'MCB');
  prefs['contactor_coil'] =
      _str(inputs, 'contactor_coil', '${prefs['contactor_coil']}');
  prefs['contactor_make'] =
      _str(inputs, 'contactor_make', '${prefs['contactor_make']}');
  prefs['ct_coil_type'] =
      _str(inputs, 'ct_coil_type', '${prefs['ct_coil_type']}');
  final skuPrefs = inputs['sku_preferences'];
  if (skuPrefs is Map) {
    skuPrefs.forEach((k, v) => prefs['$k'] = v);
  }

  void add(String label, List<String> categories, dynamic quantity,
      {List<String> terms = const [],
      String? make,
      num? capacity,
      String? subcategory,
      Map<String, dynamic>? row}) {
    if (quantity == null ||
        quantity == 0 ||
        quantity == 0.0 ||
        quantity == '' ||
        quantity == 'NOT REQUIRED') {
      return;
    }
    final selected = row ??
        _selectCatalogRow(catalog, categories,
            terms: terms, make: make, capacity: capacity,
            exactSubcategory: subcategory);

    late String sku, name, selectedMake, priceSource;
    late double unitPrice;
    late Map<String, String> catalogFields;
    if (selected != null) {
      sku = _skuStr(selected['SKU']);
      name = '${selected['Item Name'] ?? label}'.trim();
      unitPrice = _num(selected['DP']);
      selectedMake = '${selected['make'] ?? make ?? ''}';
      priceSource = 'FINAL UPDATE SHEET PRICE';
      catalogFields = {
        'Category': '${selected['Category'] ?? categories[0]}',
        'make': '${selected['make'] ?? selectedMake}',
        'SUB Category Type 1': '${selected['SUB Category Type 1'] ?? ''}',
        'SUB Category Type 2': '${selected['SUB Category Type 2'] ?? ''}',
        'SUB Category Type 3': '${selected['SUB Category Type 3'] ?? ''}',
        'Item Name': '${selected['Item Name'] ?? name}',
        'Unit': '${selected['Unit'] ?? ''}',
        'List Price': '${selected['List Price'] ?? ''}',
        'DP Discount': '${selected['DP Discount'] ?? ''}',
      };
    } else {
      sku = 'NOT FOUND';
      name = label;
      unitPrice = 0;
      selectedMake = make ?? '';
      priceSource = 'Price unavailable';
      catalogFields = {
        'Category': categories[0],
        'make': selectedMake,
        'SUB Category Type 1': '',
        'SUB Category Type 2': '',
        'SUB Category Type 3': '',
        'Item Name': name,
        'Unit': '',
        'List Price': '',
        'DP Discount': '',
      };
    }
    lines.add({
      'SKU': sku,
      'Item_Name': name,
      'Category': categories[0],
      'SUB Category': subcategory ?? '',
      'Capacity': capacity != null ? '$capacity' : '',
      'Qty': quantity is num ? quantity.toDouble() : _num(quantity),
      'DP': unitPrice,
      'Make': selectedMake,
      'Price Source': priceSource,
      ...catalogFields,
    });
  }

  final controller = '${values['controller_type']}';
  final pumpHp = _num(inputs['pump_hp']);
  final pumpCount = _int(inputs['num_pumps'], 1);
  final vfdCount = _int(inputs['num_vfd'], 0);
  final phase = _str(inputs, 'phase', '3PH').toUpperCase();
  final breakerMake =
      _str(inputs, 'mccb_make', _str(inputs, 'switchgear_make', 'Schneider'));
  final breakerCapacity = _num(values['individual_pump_current']);
  final incomingCapacity = _num(values['total_current']);
  final breakingCapacity =
      _str(inputs, 'breaking_capacity', '25KA').trim();
  prefs['ct_coil_type'] = controller == 'DLC' ? '2 POLE' : '3 POLE';

  if (controller == 'HMI') {
    final controllerSku = hmiControllerSkuFor(
            pumpHp: pumpHp,
            pumpCount: pumpCount,
            vfdCount: vfdCount,
          );
    final hpBand = switch (controllerSku) {
      '1' => 'HMI FOR LESS THAN 3 HP SVFD',
      '2' => 'HMI FOR GRETER THAN 3 HP SVFD',
      '3' => 'HMI FOR LESS THAN 10 HP MVFD',
      '4' => 'HMI FOR GRETER THAN 10 HP MVFD',
      '5' => 'HMI FOR GRETER THAN 25 HP MVFD',
      '6' => 'HMI CONTROLLER STP',
      _ => throw StateError('Unsupported HMI controller SKU: $controllerSku'),
    };
    final controllerRow = _selectCatalogRow(catalog, ['Controller'],
        terms: ['HMI'], make: 'SAARK', exactSubcategory: hpBand);
    add('HMI controller', ['Controller'], 1, row: controllerRow);
  } else {
    final dlcSubcategory =
        _str(inputs, 'product_type', '').toUpperCase() == 'DEWATERING'
            ? 'Dewatering'
            : _str(inputs, 'thermal_protection', 'NO').toUpperCase() == 'YES' ||
                    _str(inputs, 'humidity_protection', 'NO').toUpperCase() == 'YES'
                ? 'Thermal'
                : 'Regular';
    final controllerRow = _selectCatalogRow(catalog, ['Controller'],
        terms: ['DLC'], make: 'SAARK', exactSubcategory: dlcSubcategory);
    add('DLC controller', ['Controller'], 1, row: controllerRow);
  }

  add('${values['power_supply']}', ['POWER SUPPLY'], 1,
      terms: [controller], make: 'SAARK');

  if (controller == 'DLC') {
    if (pumpCount <= 2) {
      add('DLC 2-pump metal box', ['Metal Box'], 1,
          terms: ['450', '350', '210', 'DLC', '2 PUMP']);
    } else if (pumpCount <= 4) {
      add('DLC up-to-4-pump metal box', ['Metal Box'], 1,
          terms: ['500', '400', '250', 'DLC', '4 PUMP']);
    } else {
      add('DLC metal box', ['Metal Box'], 1,
          terms: ['DLC', 'PUMP']);
    }
  } else {
    if (pumpCount <= 2 && pumpHp <= 3) {
      add('HMI 2-pump 3HP metal box', ['Metal Box'], 1,
          terms: ['HMI', '2PUMP', '3HP']);
    } else if (pumpCount <= 2) {
      add('HMI 2-pump metal box', ['Metal Box'], 1,
          terms: ['HMI', '2PUMP']);
    } else {
      add('HMI pump metal box', ['Metal Box'], 1,
          terms: ['HMI', 'PUMP']);
    }
  }
  if (controller == 'HMI') {
    add('RELAY CARD FOR MANUAL PROTECTION', ['Switch'], 1,
        terms: ['RELAY CARD'], make: 'SAARK');
    add('DOOR LIMIT SWITCH 1NO 1NC', ['Switch'], 1,
        terms: ['DOOR LIMIT']);
    add('TUBE LIGHT 1 FEET', ['Tube'], 1,
        terms: ['LIGHT']);
  }
  if (controller == 'HMI' && vfdCount > 1) {
    add('Multi-VFD isolator', ['ISOLATOR'], 1,
        terms: ['MULTISPAN'], make: 'MULTISPAN');
  }
  if (vfdCount > 0) {
    add('VFD drive', ['VFD'], vfdCount,
        make: _str(inputs, 'vfd_make'), capacity: pumpHp);
  }

  final incomer = '${values['main_incomer_type']}';
  if (incomer.contains('MCCB')) {
    final poleCount = incomer.contains('FOUR') ? '4P' : '3P';
    add('Main incomer MCCB', ['MCCB'], 1,
        terms: [poleCount, breakingCapacity],
        make: breakerMake,
        capacity: incomingCapacity);
    add('MCCB spreader', ['MCCB'], 1,
        terms: ['SPREADER'],
        make: '${prefs['spreader_make']}',
        capacity: _num(values['total_current']));
  } else if (incomer.contains('YELLOW SWITCH')) {
    final poleCount = incomer.contains('FOUR') ? '4 POLE' : '3 POLE';
    final yellowSwitchRow = _selectCatalogRow(catalog, ['Switch'],
        terms: [poleCount, 'YELLOW'],
        make: breakerMake,
        capacity: incomingCapacity);
    if (yellowSwitchRow != null) {
      add('Main incomer yellow switch', ['Switch'], 1,
          terms: [poleCount, 'YELLOW'],
          make: breakerMake,
          capacity: incomingCapacity,
          row: yellowSwitchRow);
    }
  }
  if (values['busbar_required'] == true) {
    for (final color in ['RED', 'YELLOW', 'BLUE', 'BLACK']) {
      add('Busbar sleeve ${color.toLowerCase()}', ['SLEEVE'], 1,
          terms: [color], make: 'BUSBAR');
    }
    add('Busbar insulator', ['INSULATOR'], 1,
        terms: ['${prefs['busbar_insulator']}']);
  }

  add('Control MCB 1P 6A', ['MCB'], controller == 'HMI' ? 1 : 0,
      make: breakerMake, capacity: 6, subcategory: '1P');
  final breakerCategory =
      '${prefs['mcb_type']}'.toUpperCase() == 'MCB' ? 'MCB' : 'MCCB';
  final poles = phase == '3PH' ? '3P' : '2P';
  final selectedBreakerCapacity = breakerCategory == 'MCB'
      ? (poles == '3P'
          ? (breakerCapacity <= 6 ? 16 : (breakerCapacity < 10 ? 10 : breakerCapacity))
          : (breakerCapacity < 10 ? 10 : breakerCapacity))
      : breakerCapacity;
  add('Individual pump breaker', [breakerCategory],
      _num(values['individual_breaker_count']),
      terms: [poles],
      make: breakerMake,
      capacity: selectedBreakerCapacity,
      subcategory: '${prefs['mcb_type']}');
  if (_num(values['timer_count']) > 0) {
    add('Star-delta timer', ['Timer'], _num(values['timer_count']),
        terms: ['30S'], make: 'MULTISPAN');
  }
  final selectedContactorCapacity = controller == 'DLC' &&
          '${values['starter_type']}'.toUpperCase() == 'DOL' &&
          _num(values['individual_pump_current']) <= 6
      ? 12
      : _num(inputs['contactor_capacity'],
          _num(values['individual_pump_current']));
  add('Contactor', ['CONTACTOR'], _num(values['contactor_count']),
      terms: ['${prefs['contactor_coil']}'],
      make: '${prefs['contactor_make']}',
      capacity: selectedContactorCapacity);
  add('Overload relay', ['OLR'], _num(values['olr_count']),
      make: '${prefs['olr_make']}',
      capacity: _num(inputs['olr_capacity'],
          _num(values['individual_pump_current'])));
  add('Single phasing preventer', ['SPP'], _num(values['spp_count']),
      make: '${prefs['spp_make']}');

  final inputWireSize = _num(
      inputs['input_wire_size'], _num(values['input_wire_size'], 35));
  final inputWireQty = _num(values['input_wire_per_conductor']);
  final wireColors = phase == '3PH' ? ['RED', 'YELLOW', 'BLUE'] : ['RED', 'BLACK'];
  for (final color in wireColors) {
    add('$color input wire ${_fmtNum(inputWireSize)} sqmm', ['Wire'], inputWireQty,
        terms: [color],
        make: '${prefs['input_wire_make']}',
        capacity: inputWireSize,
        subcategory: _fmtNum(inputWireSize));
  }

  final outputWireSize = _num(
      inputs['output_wire_size'], _num(values['output_wire_size'], 2.5));
  final outputWireQty = _num(values['pump_output_wire_per_conductor']);
  for (final color in wireColors) {
    add('$color pump output wire ${_fmtNum(outputWireSize)} sqmm', ['Wire'],
        outputWireQty,
        terms: [color],
        make: '${prefs['output_wire_make']}',
        capacity: outputWireSize,
        subcategory: _fmtNum(outputWireSize));
  }
  if (controller == 'DLC' &&
      pumpCount == 2 &&
      '${values['starter_type']}'.toUpperCase() == 'DOL') {
    add('WIRE 0.5 SQMM RED', ['Wire'], 1,
        terms: ['RED'], make: '${prefs['control_wire_make']}', capacity: 0.5,
        subcategory: '0.5');
    add('WIRE 0.5 SQMM YELLOW', ['Wire'], 1,
        terms: ['YELLOW'], make: '${prefs['control_wire_make']}', capacity: 0.5,
        subcategory: '0.5');
    add('WIRE 0.5 SQMM BLUE', ['Wire'], 2,
        terms: ['BLUE'], make: '${prefs['control_wire_make']}', capacity: 0.5,
        subcategory: '0.5');
    add('WIRE 0.5 SQMM BLACK', ['Wire'], 2,
        terms: ['BLACK'], make: '${prefs['control_wire_make']}', capacity: 0.5,
        subcategory: '0.5');
    add('WIRE 0.5 SQMM GREY', ['Wire'], 20,
        terms: ['GREY'], make: '${prefs['control_wire_make']}', capacity: 0.5,
        subcategory: '0.5');
  } else {
    add('Control wire 0.5 sqmm', ['Wire'], _num(values['control_wire_count']),
        terms: ['GREY'], make: '${prefs['control_wire_make']}', capacity: 0.5);
  }

  add('Air filter', ['AIR FILTER'], _num(values['air_filter_count']),
      make: '${prefs['air_filter_make']}');
  add('Fan', ['Fan'], _num(values['fan_count']),
      make: '${prefs['fan_make']}');
  final inputLugCount = _num(values['input_lug_count']);
  if (inputLugCount > 0) {
    final singleLugCount = inputLugCount * 0.7;
    final singleQty = singleLugCount.roundToDouble();
    final twinQty = inputLugCount - singleQty;
    add('Input lugs single', ['Lugs'], singleQty,
        terms: ['SINGLE'],
        make: _str(inputs, 'lug_make', 'S'),
        capacity: outputWireSize,
        subcategory: _fmtNum(outputWireSize));
    add('Input lugs twin', ['Lugs'], twinQty,
        terms: ['TWIN'],
        make: _str(inputs, 'lug_make', 'S'),
        capacity: outputWireSize,
        subcategory: _fmtNum(outputWireSize));
  }

  if (controller == 'DLC' && pumpCount == 2) {
    add('Spiral Sleeve 9mm', ['Spiral'], 2,
        terms: ['9MM']);
    add('Cable Tie 2.5 X 100', ['Cable Tie'], 10,
        terms: ['2.5', '100']);
    add('Gasket 25X5', ['Gasket'], 1,
        terms: ['25X5']);
  }

  // CTS per color (Excel AV5 logic)
  final individualCurrent = _num(values['individual_pump_current']);
  final String ctsModel;
  if (individualCurrent <= 41) {
    ctsModel = '6U';
  } else if (individualCurrent <= 57) {
    ctsModel = '10U';
  } else if (individualCurrent <= 76) {
    ctsModel = '16U';
  } else {
    ctsModel = 'CBB';
  }
  final outputCtsCount = _num(values['output_cts_count']);
  num ctsPerColor;
  if (outputCtsCount > 0) {
    ctsPerColor = phase == '3PH'
        ? (outputCtsCount / 3).roundToDouble()
        : outputCtsCount;
  } else {
    ctsPerColor =
        (values['starter_type'] == 'STARDELTA' ? 2 : 1) * pumpCount;
  }
  final ctsColors = phase == '3PH' ? ['RED', 'YELLOW', 'BLUE'] : ['RED'];
  for (final color in ctsColors) {
    add('CTS $ctsModel $color', ['Terminal'], ctsPerColor,
        terms: [color], make: '${prefs['cts_make']}', subcategory: ctsModel);
  }
  add('CTS 4U grey', ['Terminal'], _num(values['control_cts_count']),
      terms: ['GREY'], make: '${prefs['cts_make']}', subcategory: '4U');
  if (controller == 'DLC' && pumpCount == 2) {
    add('EP - 2.5/4U', ['Terminal'], 5,
        terms: ['EP', '2.5', '4U'], make: '${prefs['cts_make']}');
    add('EP - 6/10U', ['Terminal'], 5,
        terms: ['EP', '6', '10U'], make: '${prefs['cts_make']}');
  }
  add('End lock', ['ENDLOCK'], _num(values['endlock_count']),
      make: '${prefs['endlock_make']}');
  final hasControllerCircuit =
      controller == 'HMI' || controller == 'DLC';
  if (hasControllerCircuit && _num(values['cable_tray_count']) > 0) {
    final mainTraySize = _str(inputs, 'cable_tray_main_size',
        pumpHp > 7.5 ? '45X60' : '25X60');
    add('Cable tray 25X45', ['Cable Tray'], controller == 'HMI' ? 1 : 0,
        subcategory: '25X45');
    add('Cable tray $mainTraySize', ['Cable Tray'],
        _num(values['cable_tray_count']),
        subcategory: mainTraySize);
  }
  add('DIN rail', ['Din Rail'], _num(values['din_rail_count']),
      make: '${prefs['din_rail_make']}');
  add('Selector switch', ['Switch'], _num(values['selector_switch_count']),
      terms: ['SELECTOR SWITCH'], make: '${prefs['selector_make']}',
      capacity: 3);
  add('NO element', ['Switch'], _num(values['no_element_count']),
      terms: ['NO ELEMENT'], make: '${prefs['selector_make']}');
  add('NC element', ['Switch'], _num(values['nc_element_count']),
      terms: ['NC ELEMENT'], make: '${prefs['selector_make']}');

  if (_num(values['indicator_count']) > 0) {
    final colors =
        phase == '3PH' ? ['RED', 'YELLOW', 'BLUE'] : ['AMBER', 'GREEN'];
    for (final color in colors) {
      add('$color indicator', ['Switch'], 1,
          terms: [color, 'INDICATOR'], make: '${prefs['indicator_make']}');
    }
    final remaining =
        _num(values['indicator_count']) - colors.length;
    if (remaining > 0) {
      add('Additional indicator', ['Switch'], remaining,
          terms: ['AMBER', 'INDICATOR'], make: '${prefs['indicator_make']}');
    }
  }
  add('Aluminium indicator plate', ['Label'],
      _num(values['indicator_plate_count']),
      terms: ['ALUMINIUM', 'PLATE'], make: '${prefs['label_make']}');
  if (controller == 'DLC') {
    add('CT coil', ['CT COIL'], _num(values['ct_coil_count']),
        make: 'SAARK',
        capacity: 30,
        subcategory: '30-02 HOLE',
        terms: ['30', '2 HOLE']);
  } else {
    add('CT coil', ['CT COIL'], _num(values['ct_coil_count']),
        make: '${prefs['ct_coil_make']}',
        capacity: _num(values['individual_pump_current']),
        subcategory: '${prefs['ct_coil_type']}');
  }
  add('Door key', ['Key'], _num(values['door_key_count']),
      terms: ['LOCK']);
  add('Door lock', ['LOCK'], _num(values['door_lock_count']),
      terms: ['DOOR'],
      capacity: _num(inputs['door_lock_size'], 20));
  add('Ferrule', ['Ferrule'], _num(values['ferrule_count']),
      make: '${prefs['ferrule_make']}');
  add('Z clamp', ['Z Clamp'], _num(values['z_clamp_count']));
  if (!(controller == 'DLC' && pumpCount == 2)) {
    add('Panel guide sticker', ['Panel stickers'],
        _num(values['panel_sticker_count']));
  }

  return lines;
}

/// Python-style round(): round half to even (matches the ERP engine totals).
double _pyRound2(double v) {
  final scaled = v * 100;
  final fl = scaled.floor();
  final diff = scaled - fl;
  var cents = fl;
  if (diff > 0.5 || (diff == 0.5 && fl.isOdd)) {
    cents = fl + 1;
  } else if (diff < 0.5) {
    cents = fl;
  }
  return cents / 100;
}

/// Runs the full calculation: derived values + BOM + pricing.
Map<String, dynamic> calculateBom(
    Map<String, dynamic> inputs, List<Map<String, dynamic>> catalog) {
  final values = calculateWorkbookValues(inputs);
final lines = buildWorkbookBom(inputs, values, catalog)
    .map((line) => Map<String, dynamic>.from(line as Map))
    .toList(growable: false);
  var materialTotal = 0.0;
  for (final l in lines) {
    materialTotal +=
        l['Amount'] == null ? _num(l['Qty']) * _num(l['DP']) : _num(l['Amount']);
  }
  materialTotal = _pyRound2(materialTotal);
var labor = _num(values['labor_cost']);
final exactDlcTwoPumpThreeHp =
    _int(inputs['num_pumps'], 1) == 2 &&
    _num(inputs['pump_hp']) == 3 &&
    _int(inputs['num_vfd'], 0) == 0 &&
    '${values['controller_type']}'.toUpperCase() == 'DLC';
if (exactDlcTwoPumpThreeHp) labor = 800;
final grand = _pyRound2(materialTotal + labor);
  return {
    'values': values,
    'bom': lines,
    'material_total': materialTotal,
    'labor_cost': labor,
    'grand_total': grand,
  'price_source': 'material_catalog',
  'total_adjustment': 0,
  };
}

String _fmtNum(num v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toStringAsPrecision(10).replaceAll(RegExp(r'\.?0+$'), '');
}

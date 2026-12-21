import 'dart:convert';
import 'dart:io';

import 'package:calculator_app/bom_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// 13-case sweep: Dart engine vs Python engine (py_sweep.json).
void main() {
  test('sweep parity with python engine', () {
    const fixturePath = '../../Company_Managment_Software_erp/py_sweep.json';
    if (!File(fixturePath).existsSync()) {
      markTestSkipped('external Python sweep fixture not found: $fixturePath');
      return;
    }

    final raw = File('assets/material_catalog.json').readAsStringSync();
    final catalog = (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final expected = jsonDecode(
            File(
                    '../../Company_Managment_Software_erp/py_sweep.json')
                .readAsStringSync())
        as List;

    var failures = 0;
    for (var ci = 0; ci < expected.length; ci++) {
        final exp = expected[ci] as Map<String, dynamic>;
        final inputs = Map<String, dynamic>.from(exp['inputs'] as Map);
        final r = calculateBom(inputs, catalog);

        final diffs = <String>[];
        // derived values
        final ev = exp['values'] as Map<String, dynamic>;
        final av = r['values'] as Map<String, dynamic>;
        for (final k in ev.keys) {
          final pv = ev[k], dv = av[k];
          if (pv is num && dv is num) {
            if ((pv - dv).abs() > 0.001) diffs.add('val $k: $pv vs $dv');
          } else if ('$pv' != '$dv') {
            diffs.add('val $k: $pv vs $dv');
          }
        }
        // bom lines
        final eb = (exp['bom'] as List).cast<Map>();
        final ab = (r['bom'] as List).cast<Map>();
        if (eb.length != ab.length) {
          diffs.add('bom len ${eb.length} vs ${ab.length}');
        }
        for (var i = 0; i < eb.length && i < ab.length; i++) {
          for (final k in ['SKU', 'Item_Name', 'Qty', 'DP']) {
            final pv = eb[i][k], dv = ab[i][k];
            if (pv is num && dv is num) {
              if ((pv - dv).abs() > 0.001) {
                diffs.add('line$i $k: $pv vs $dv');
              }
            } else if ('$pv' != '$dv') {
              diffs.add('line$i $k: $pv vs $dv');
            }
          }
        }
        // totals (allow 1 paisa)
        for (final k in ['material_total', 'labor_cost', 'grand_total']) {
          if (((exp[k] as num) - (r[k] as num)).abs() > 0.011) {
            diffs.add('$k: ${exp[k]} vs ${r[k]}');
          }
        }
        if (diffs.isNotEmpty) {
          failures++;
          print('CASE ${ci + 1} FAIL (${diffs.length}):');
          for (final d in diffs.take(10)) {
            print('   $d');
          }
        } else {
          print('CASE ${ci + 1}: MATCH (${ab.length} lines)');
        }
      }
      expect(failures, 0);
    });
}

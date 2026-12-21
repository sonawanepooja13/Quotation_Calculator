import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'amount_in_words.dart';
import 'bom_engine.dart';

/// Material & Labor Calculator — Flutter port of the HTML redesign.
/// Mirrors the client-side sizing rules (BOM engine stays server-side).
class MaterialLaborCalculator extends StatefulWidget {
  const MaterialLaborCalculator({super.key});

  @override
  State<MaterialLaborCalculator> createState() =>
      _MaterialLaborCalculatorState();
}

class _MaterialLaborCalculatorState extends State<MaterialLaborCalculator> {
  // Theme (matches the HTML :root vars)
  static const _bg = Color(0xFF141518);
  static const _panel = Color(0xFF1C1D22);
  static const _panel2 = Color(0xFF23252B);
  static const _border = Color(0xFF2E3038);
  static const _text = Color(0xFFE9E9EC);
  static const _muted = Color(0xFF9A9CA6);
  static const _accent = Color(0xFFF26B2A);

  // ── Product & Pump ──
  String _productType = 'HYPN';
  String _pumpType = 'Submersible Pump';
  final _hpCtrl = TextEditingController(text: '20');
  final _flcCtrl = TextEditingController(text: '40');
  int _numPumps = 3;
  int _numVfds = 3;
  String _phase = '3PH';

  // ── Power & Starter ──
  String _starterType = 'DOL';
  String _switchgearMake = 'Schneider';
  String _vfdMake = 'Delta';
  String _multiVfdBypass = 'NO';

  // ── Panel Options ──
  String _panelApp = 'DOMESTIC';
  String _enclosure = 'INDOOR';
  String _olr = 'NO';
  String _indicator = 'NO';
  String _thermal = 'YES';
  String _humidity = 'NO';

  // ── Wiring ──
  final _inputCableCtrl = TextEditingController(text: '5');
  final _outputWireCtrl = TextEditingController(text: '9');

  // ── Toolbar ──
  final _marginCtrl = TextEditingController(text: '0');

  // ── BOM result ──
  List<Map<String, dynamic>> _catalog = [];
  Map<String, dynamic>? _bomResult;
  List<Map<String, dynamic>> _editableBom = [];
  bool _calculating = false;

  @override
  void initState() {
    super.initState();
    loadMaterialCatalog().then((c) {
      if (mounted) setState(() => _catalog = c);
    });
  }

  static const _productTypes = ['HYPN', 'STP', 'WTP', 'DEWATERING'];
  static const _pumpTypes = [
    'Submersible Pump',
    'Booster Pump',
    'Vertical Inline Pump',
  ];
  static const _phases = ['3PH', '1PH'];
  static const _starterTypes = ['DOL', 'STAR-DELTA', 'AUTOMATIC SELECTOR'];
  static const _switchgearMakes = ['Schneider', 'L&T', 'Siemens'];
  static const _vfdMakes = ['Delta', 'Danfoss', 'Schneider Electric'];
  static const _yesNo = ['NO', 'YES'];
  static const _olrOptions = ['NO', 'YES', 'AUTOMATIC SELECTOR'];
  static const _panelApps = ['DOMESTIC', 'INDUSTRIAL'];
  static const _enclosures = ['INDOOR', 'OUTDOOR', 'RITTAL'];

  static const _skuNames = {
    '1': 'AI-PCU01 HMI (<=3 HP SVFD)',
    '2': 'AI-PCU02 HMI (>3 HP SVFD)',
    '3': 'AIPCU HMI CONTROLLER MULTIVFD (<10 HP MVFD)',
    '4': 'AIPCU HMI CONTROLLER MULTIVFD (>=10 and <25 HP MVFD)',
    '5': 'AIPCU HMI CONTROLLER MULTIVFD (>=25 HP MVFD)',
    '6': 'HMI CONTROLLER STP',
    '10': 'DLC02 DEWATERING',
    '9': 'DLC02 (Regular)',
    '11': 'DLC02 (Thermal and moisture protection)',
  };

  @override
  void dispose() {
    _hpCtrl.dispose();
    _flcCtrl.dispose();
    _inputCableCtrl.dispose();
    _outputWireCtrl.dispose();
    _marginCtrl.dispose();
    super.dispose();
  }

  // ── Live sizing (mirrors the HTML recalc()) ──
  double get _hp => double.tryParse(_hpCtrl.text) ?? 0;
  double get _flc {
    final t = _flcCtrl.text.trim();
    if (t.isEmpty) return _round(_hp * 2, 2);
    return double.tryParse(t) ?? 0;
  }

  int get _multiplier => _numVfds > 0 ? _numVfds : _numPumps;
  double get _totalCurrent => _round(_flc * _multiplier, 2);

  String get _kwText {
    final kw = _round(_hp * 0.7457, 1);
    return '$kw kW (${_formatNum(_hp)} HP)';
  }

  String get _sku {
    if (_numVfds == 0) {
      return _thermal == 'YES' || _humidity == 'YES' ? '11' : '9';
    }
    if (_hp <= 0 || _numPumps < 1) return 'PENDING';
    return hmiControllerSkuFor(
      pumpHp: _hp,
      pumpCount: _numPumps,
      vfdCount: _numVfds,
    );
  }

  String get _family {
    if (_sku == 'PENDING') return 'Waiting for pump data';
    final skuNumber = int.tryParse(_sku);
    return skuNumber != null && skuNumber >= 9 ? 'DLC' : 'HMI';
  }
  String get _basis =>
      _numVfds > 0 ? 'Current × number of VFDs' : 'Current × number of pumps';
  String get _ctrlText => _sku == 'PENDING'
      ? 'Enter Pump HP'
      : 'SKU $_sku — ${_skuNames[_sku] ?? 'See controller list'}';

  double _round(double v, int dp) {
    final f = pow10(dp);
    return (v * f).round() / f;
  }

  double pow10(int dp) {
    var r = 1.0;
    for (var i = 0; i < dp; i++) {
      r *= 10;
    }
    return r;
  }

  String _formatNum(double v) {
    if (v == v.truncateToDouble()) return v.toInt().toString();
    return v.toStringAsPrecision(10).replaceAll(RegExp(r'\.?0+$'), '');
  }

  void _reset() {
    setState(() {
      _productType = 'HYPN';
      _pumpType = 'Submersible Pump';
      _hpCtrl.text = '20';
      _flcCtrl.text = '40';
      _numPumps = 3;
      _numVfds = 3;
      _phase = '3PH';
      _starterType = 'DOL';
      _switchgearMake = 'Schneider';
      _vfdMake = 'Delta';
      _multiVfdBypass = 'NO';
      _panelApp = 'DOMESTIC';
      _enclosure = 'INDOOR';
      _olr = 'NO';
      _indicator = 'NO';
      _thermal = 'YES';
      _humidity = 'NO';
      _inputCableCtrl.text = '5';
      _outputWireCtrl.text = '9';
      _marginCtrl.text = '0';
      _bomResult = null;
      _editableBom = [];
    });
  }

  Map<String, dynamic> _engineInputs() {
    // Map UI starter labels to the workbook's values
    var starter = _starterType.toUpperCase().replaceAll(RegExp(r'[-\s]'), '');
    if (starter == 'AUTOMATICSELECTOR') starter = 'AUTOMATIC SELECTOR';
    final cableLen = _inputCableCtrl.text.trim();
    return {
      'product_type': _productType,
      'pump_model': _pumpType,
      'switchgear_make': _switchgearMake,
      'panel_application': _panelApp,
      'vfd_make': _vfdMake,
      'phase': _phase,
      'pump_current': _flcCtrl.text.trim(),
      'pump_hp': _hpCtrl.text.trim(),
      'num_pumps': _numPumps,
      'starter_type': starter,
      'num_vfd': _numVfds,
      'multivfd_bypass': _multiVfdBypass,
      'olr_required': _olr,
      'indicator_required': _indicator,
      'panel_type': _enclosure,
      'thermal_protection': _thermal,
      'humidity_protection': _humidity,
      'input_wire_type': cableLen.isEmpty ? '5 meter' : '$cableLen meter',
      'output_wire_multiplier': _num(_outputWireCtrl.text, 9),
      // Sheet uses the switchgear make for contactor/OLR selection
      'contactor_make': _switchgearMake,
      'olr_make': _switchgearMake,
    };
  }

  Future<void> _importPriceList() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final bytes = result.files.first.bytes;
      if (bytes == null) {
        _toast('Could not read the selected XLSX file');
        return;
      }

      final workbook = Excel.decodeBytes(Uint8List.fromList(bytes));
      final sheet = workbook.tables['FINAL UPDATE SHEET PRICE'];
      if (sheet == null) {
        _toast('Sheet "FINAL UPDATE SHEET PRICE" was not found');
        return;
      }

      final headers = sheet.rows.first
          .map((cell) => _excelText(cell?.value).trim())
          .toList();
      final imported = <Map<String, dynamic>>[];

      for (var rowIndex = 1; rowIndex < sheet.rows.length; rowIndex++) {
        final row = sheet.rows[rowIndex];
        final rowMap = <String, dynamic>{};
        for (var columnIndex = 0;
            columnIndex < headers.length;
            columnIndex++) {
          final header = headers[columnIndex];
          if (header.isEmpty) continue;
          rowMap[header] = columnIndex < row.length
              ? _excelText(row[columnIndex]?.value)
              : '';
        }
        if ((rowMap['SKU'] ?? '').toString().trim().isNotEmpty) {
          imported.add(rowMap);
        }
      }

      if (imported.isEmpty) {
        _toast('No catalog rows found in the selected workbook');
        return;
      }

      setState(() {
        _catalog = imported;
        _bomResult = null;
        _editableBom = [];
      });
      await _runBom();
      _toast('${imported.length} price-list rows loaded');
    } catch (error) {
      _toast('Price-list import failed: $error');
    }
  }

  String _excelText(CellValue? value) {
    if (value == null) return '';
    if (value is TextCellValue) return value.value.text ?? '';
    if (value is IntCellValue) return value.value.toString();
    if (value is DoubleCellValue) {
      final number = value.value;
      return number == number.roundToDouble()
          ? number.toInt().toString()
          : number.toString();
    }
    if (value is BoolCellValue) return value.value ? 'TRUE' : 'FALSE';
    if (value is FormulaCellValue) return value.formula;
    if (value is DateCellValue) return value.asDateTimeLocal().toString();
    return value.toString();
  }

  Future<void> _runBom() async {
    if (_catalog.isEmpty) {
      _toast('Material catalog still loading…');
      return;
    }
    setState(() => _calculating = true);
    try {
      // Yield once so the spinner paints before the heavy selection runs
      await Future.delayed(Duration.zero);
      final result = calculateBom(_engineInputs(), _catalog);
      setState(() {
        _bomResult = result;
        _editableBom = (result['bom'] as List)
            .map((line) => Map<String, dynamic>.from(line as Map))
            .toList();
        _calculating = false;
      });
    } catch (e) {
      setState(() => _calculating = false);
      _toast('Calculation error: $e');
    }
  }

  double _num(String s, double def) => double.tryParse(s.trim()) ?? def;

  String _inr(num v) => formatRupees(v);

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: _accent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── UI helpers ──
  Widget _label(String text, {String? unit}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(text, style: const TextStyle(color: _muted, fontSize: 12)),
          if (unit != null)
            Text(' $unit', style: const TextStyle(color: _muted, fontSize: 11)),
        ],
      ),
    );
  }

  InputDecoration _inputDeco({String? hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: _muted, fontSize: 13),
      filled: true,
      fillColor: _panel2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: _border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: _accent, width: 2),
      ),
    );
  }

  Widget _dropdown<T>({
    required T value,
    required List<T> items,
    required void Function(T?) onChanged,
    String Function(T)? labelOf,
  }) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      dropdownColor: _panel2,
      style: const TextStyle(color: _text, fontSize: 13),
      icon: const Icon(Icons.arrow_drop_down, color: _muted, size: 20),
      decoration: _inputDeco(),
      items: items
          .map(
            (e) => DropdownMenuItem<T>(
              value: e,
              child: Text(
                labelOf?.call(e) ?? e.toString(),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _text, fontSize: 13),
              ),
            ),
          )
          .toList(),
      onChanged: (v) {
        if (v != null) {
          setState(() => onChanged(v));
        }
      },
    );
  }

  double _liveMaterialTotal() {
    var total = 0.0;
    for (final line in _editableBom) {
      final qty = _num('${line['Qty']}', 0);
      final dp = _num('${line['DP']}', 0);
      total += qty * dp;
    }
    return (_pyRound2ForUi(total) * 100).round() / 100;
  }

  double _pyRound2ForUi(double value) {
    final scaled = value * 100;
    final floor = scaled.floor();
    final diff = scaled - floor;
    if (diff > 0.5 || (diff == 0.5 && floor.isOdd)) return (floor + 1) / 100;
    return floor / 100;
  }

  double _liveBaseTotal() {
    if (_bomResult == null) return 0;
    final labor = _num('${(_bomResult!['labor_cost'])}', 0);
    return _liveMaterialTotal() + labor;
  }

  void _selectBomCatalogItem(int index, Map<String, dynamic> selected) {
    setState(() {
      final current = _editableBom[index];
      _editableBom[index] = {
        ...current,
        'SKU': selected['SKU']?.toString().replaceAll('.0', '') ?? current['SKU'],
        'Item_Name': selected['Item Name'] ?? current['Item_Name'],
        'Item Name': selected['Item Name'] ?? current['Item_Name'],
        'Category': selected['Category'] ?? current['Category'],
        'Make': selected['make'] ?? current['Make'],
        'make': selected['make'] ?? current['make'],
        'Unit': selected['Unit'] ?? current['Unit'],
        'List Price': selected['List Price'] ?? current['List Price'],
        'DP Discount': selected['DP Discount'] ?? current['DP Discount'],
        'DP': _num('${selected['DP']}', _num('${current['DP']}', 0)),
        'Price Source': 'Manual catalog selection',
      };
      final qty = _num('${_editableBom[index]['Qty']}', 0);
      _editableBom[index]['Amount'] = qty * _num('${_editableBom[index]['DP']}', 0);
    });
  }

  Widget _readOnlyField(String value) {
    return Container(
      width: double.infinity,
      height: 58,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: _panel2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _accent),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.visible,
              style: const TextStyle(
                color: _text,
                fontSize: 12,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _numberField(
    TextEditingController ctrl, {
    String? unit,
    List<TextInputFormatter>? formatters,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: formatters,
      style: const TextStyle(color: _text, fontSize: 13),
      decoration: _inputDeco().copyWith(
        suffixText: unit,
        suffixStyle: const TextStyle(color: _muted, fontSize: 11),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  /// Two fields per row, matching the HTML .grid 2-column layout.
  Widget _pair(Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              const SizedBox(height: 12),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 16),
            Expanded(child: right),
          ],
        );
      },
    );
  }

  Widget _section(String title, List<Widget> fields) {
    final rows = <Widget>[];
    for (var i = 0; i < fields.length; i += 2) {
      final left = fields[i];
      final right = i + 1 < fields.length ? fields[i + 1] : const Spacer();
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < fields.length ? 12 : 0),
          child: _pair(left, right),
        ),
      );
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: _accent,
              fontSize: 12,
              letterSpacing: 1,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {bool muted = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: muted ? _muted : _text,
                fontSize: 13,
                fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvLast(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: _muted,
                fontSize: 13,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton(
    String label, {
    bool primary = false,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: primary ? _accent : _panel2,
        foregroundColor: primary ? Colors.white : _text,
        side: BorderSide(color: primary ? _accent : _border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _card({required Widget child, EdgeInsets? padding}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ──
            Container(
              width: double.infinity,
              color: _accent,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 700) {
                    return const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SAARK EXPLORATION PRIVATE LIMITED',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Sales & Marketing › Material & Labor Calculator',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    );
                  }
                  return const Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runAlignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'SAARK EXPLORATION PRIVATE LIMITED',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      Text(
                        'Sales & Marketing › Material & Labor Calculator',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  );
                },
              ),
            ),
            // ── Body ──
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                    children: [
                      // Toolbar
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          const Text(
                            'Material & Labor Calculator',
                            style: TextStyle(
                              color: _accent,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 220,
                                child: _dropdown<String>(
                                  value: 'Customer (0%)',
                                  items: const [
                                    'Customer (0%)',
                                    'Customer A (5%)',
                                  ],
                                  onChanged: (_) {},
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 110,
                                child: TextField(
                                  controller: _marginCtrl,
                                  keyboardType: TextInputType.number,
                                  style: const TextStyle(
                                    color: _text,
                                    fontSize: 13,
                                  ),
                                  decoration: _inputDeco(),
                                  onChanged: (_) {},
                                ),
                              ),
                              const SizedBox(width: 10),
                              _actionButton(
                                '+ Customer',
                                onTap: () =>
                                    _toast('Customer add — coming soon'),
                              ),
                              const SizedBox(width: 10),
                              _actionButton(
                                'Price List',
                                onTap: _importPriceList,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // Inputs + Summary
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth > 900;
                          final inputs = _inputsCard();
                          final summary = _summaryCard();
                          if (!wide) {
                            return Column(
                              children: [
                                inputs,
                                const SizedBox(height: 20),
                                summary,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: inputs),
                              const SizedBox(width: 20),
                              Expanded(flex: 3, child: summary),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      // Actions
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _actionButton('Reset', onTap: _reset),
                          _actionButton(
                            'Download BOM in PDF',
                            onTap: () => _toast('PDF export — coming soon'),
                          ),
                          _actionButton(
                            'Download BOM in Excel',
                            onTap: () => _toast('Excel export — coming soon'),
                          ),
                          _actionButton(
                            'Calculate BOM',
                            primary: true,
                            onTap: _calculating ? () {} : _runBom,
                          ),
                        ],
                      ),
                      if (_calculating)
                        const Padding(
                          padding: EdgeInsets.only(top: 20),
                          child: Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: _accent,
                              ),
                            ),
                          ),
                        ),
                      if (_bomResult != null) ...[
                        const SizedBox(height: 20),
                        _bomResultsCard(),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputsCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _section('Product & Pump', [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Product type'),
                _dropdown<String>(
                  value: _productType,
                  items: _productTypes,
                  onChanged: (v) => _productType = v!,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Pump type'),
                _dropdown<String>(
                  value: _pumpType,
                  items: _pumpTypes,
                  onChanged: (v) => _pumpType = v!,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Pump HP'),
                _numberField(
                  _hpCtrl,
                  formatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Pump current (FLC)', unit: 'A'),
                _numberField(
                  _flcCtrl,
                  formatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Number of pumps'),
                _dropdown<int>(
                  value: _numPumps,
                  items: List.generate(6, (i) => i + 1),
                  onChanged: (v) => _numPumps = v!,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Number of VFDs'),
                _dropdown<int>(
                  value: _numVfds,
                  items: List.generate(7, (i) => i),
                  onChanged: (v) => _numVfds = v!,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Phase'),
                _dropdown<String>(
                  value: _phase,
                  items: _phases,
                  onChanged: (v) => _phase = v!,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Selected controller'),
                _readOnlyField(_ctrlText),
              ],
            ),
          ]),
          _section('Power & Starter', [
            _dropdownField(
              'Starter type',
              _starterType,
              _starterTypes,
              (v) => _starterType = v!,
            ),
            _dropdownField(
              'Switchgear make',
              _switchgearMake,
              _switchgearMakes,
              (v) => _switchgearMake = v!,
            ),
            _dropdownField(
              'VFD make',
              _vfdMake,
              _vfdMakes,
              (v) => _vfdMake = v!,
            ),
            _dropdownField(
              'Multi-VFD bypass',
              _multiVfdBypass,
              _yesNo,
              (v) => _multiVfdBypass = v!,
            ),
          ]),
          _section('Panel Options', [
            _dropdownField(
              'Panel application',
              _panelApp,
              _panelApps,
              (v) => _panelApp = v!,
            ),
            _dropdownField(
              'Enclosure',
              _enclosure,
              _enclosures,
              (v) => _enclosure = v!,
            ),
            _dropdownField('OLR required', _olr, _olrOptions, (v) => _olr = v!),
            _dropdownField(
              'Indicator needed',
              _indicator,
              _yesNo,
              (v) => _indicator = v!,
            ),
            _dropdownField(
              'Thermal protection',
              _thermal,
              _yesNo,
              (v) => _thermal = v!,
            ),
            _dropdownField(
              'Humidity protection',
              _humidity,
              _yesNo,
              (v) => _humidity = v!,
            ),
          ]),
          _section('Wiring', [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Input cable length', unit: 'm'),
                _numberField(_inputCableCtrl),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Output wire length multiplier'),
                _numberField(_outputWireCtrl),
              ],
            ),
          ]),
        ],
      ),
    );
  }

  Widget _dropdownField(
    String label,
    String value,
    List<String> items,
    void Function(String?) onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(label),
        _dropdown<String>(value: value, items: items, onChanged: onChanged),
      ],
    );
  }

  Widget _summaryCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SAARK EXPLORATION PRIVATE LIMITED',
            style: TextStyle(
              color: _accent,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Live sizing summary — updates as you type',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          _kv('Power', _kwText),
          _kv('Individual pump current', '${_formatNum(_flc)} A'),
          _kv('Total panel current', '${_formatNum(_totalCurrent)} A'),
          _kv('Controller', _ctrlText),
          _kv('Controller family', _family),
          _kv('Current basis', _basis),
          if (_bomResult != null) ...[
            _kvLast(
              'Main incomer',
              '${(_bomResult!['values'] as Map)['main_incomer_type']}',
            ),
            _kvLast(
              'Starter & contactors',
              '${(_bomResult!['values'] as Map)['starter_type']} (${(_bomResult!['values'] as Map)['contactor_count']} Contactors)',
            ),
            _kvLast(
              'Busbar required',
              (_bomResult!['values'] as Map)['busbar_required'] == true
                  ? 'YES'
                  : 'NO',
            ),
            _kvLast('Grand total', _inr(_grandTotal())),
          ] else ...[
            _kvLast('Main incomer', 'from BOM engine'),
            _kvLast('Starter & contactors', 'from BOM engine'),
            _kvLast('Busbar required', 'from BOM engine'),
            _kvLast('Grand total', 'from BOM engine'),
          ],
          const SizedBox(height: 10),
          Text(
            'Controller and current use the same thresholds as the sizing engine. '
            'Incomer, starter, busbar and pricing come from the BOM calculation.',
            style: GoogleFonts.jetBrainsMono(
              color: _muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  double _grandTotal() {
    final base = _liveBaseTotal();
    final margin = _num(_marginCtrl.text, 0);
    return ((base * (1 + margin / 100)) * 100).round() / 100;
  }

  Widget _bomResultsCard() {
    final bom = _editableBom.isNotEmpty
        ? _editableBom
        : (_bomResult!['bom'] as List).cast<Map<String, dynamic>>();
    final values = _bomResult!['values'] as Map<String, dynamic>;
    final material = _liveMaterialTotal();
    final labor = _num('${_bomResult!['labor_cost']}', 0);
    final base = _liveBaseTotal();
    final totalAdjustment = _num('${_bomResult!['total_adjustment']}', 0);
    final margin = _num(_marginCtrl.text, 0);
    final adj = ((base * margin / 100) * 100).round() / 100;
    final grand = ((base + adj) * 100).round() / 100;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'BILL OF MATERIALS',
                style: TextStyle(
                  color: _accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              Text(
                '${bom.length} items',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _accent, width: 1.5)),
            ),
            child: const Row(
              children: [
                SizedBox(width: 34, child: Text('#', style: _hStyle)),
                SizedBox(width: 62, child: Text('SKU', style: _hStyle)),
                Expanded(flex: 4, child: Text('ITEM NAME', style: _hStyle)),
                Expanded(child: Text('QTY', style: _hStyle)),
                Expanded(child: Text('UNIT DP', style: _hStyle)),
                Expanded(child: Text('TOTAL DP', style: _hStyle)),
              ],
            ),
          ),
          ...List.generate(bom.length, (i) {
            final it = bom[i];
            final qty = _num('${it['Qty']}', 0);
            final dp = _num('${it['DP']}', 0);
            final zebra = i.isOdd;
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: zebra ? const Color(0xFF1A1B1F) : Colors.transparent,
                border: const Border(
                  bottom: BorderSide(color: Color(0xFF24262C)),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ),
                  SizedBox(
                    width: 62,
                    child: Text(
                      '${it['SKU']}',
                      style: const TextStyle(
                        color: Color(0xFFD84315),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Builder(
                      builder: (context) {
                        final category = '${it['Category']}';
                        final options = _catalog
                            .where((row) =>
                                '${row['Category']}'.trim().toLowerCase() ==
                                category.trim().toLowerCase())
                            .map((row) => '${row['Item Name']}')
                            .where((name) => name.trim().isNotEmpty)
                            .toSet()
                            .toList();
                        if (!options.contains('${it['Item_Name']}')) {
                          options.insert(0, '${it['Item_Name']}');
                        }
                        return DropdownButtonFormField<String>(
                          initialValue: '${it['Item_Name']}',
                          isExpanded: true,
                          isDense: true,
                          dropdownColor: _panel2,
                          decoration: _inputDeco().copyWith(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          ),
                          style: const TextStyle(color: _text, fontSize: 11),
                          items: options
                              .map((name) => DropdownMenuItem<String>(
                                    value: name,
                                    child: Text(name, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (name) {
                            if (name == null) return;
                            final selected = _catalog.cast<Map<String, dynamic>>().firstWhere(
                              (row) =>
                                  '${row['Item Name']}'.trim() == name.trim() &&
                                  '${row['Category']}'.trim().toLowerCase() ==
                                      category.trim().toLowerCase(),
                              orElse: () => it,
                            );
                            _selectBomCatalogItem(i, selected);
                          },
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _fmtQty(qty),
                      style: const TextStyle(color: _text, fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('dp-$i-${it['SKU']}-$dp'),
                      initialValue: dp.toStringAsFixed(dp % 1 == 0 ? 0 : 2),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: _text, fontSize: 11),
                      decoration: _inputDeco().copyWith(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      onChanged: (value) {
                        final parsed = double.tryParse(value);
                        if (parsed == null) return;
                        setState(() {
                          _editableBom[i]['DP'] = parsed;
                          final qty = _num('${_editableBom[i]['Qty']}', 0);
                          _editableBom[i]['Amount'] = qty * parsed;
                          _editableBom[i]['Price Source'] = 'Manual DP edit';
                        });
                      },
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _inr(
                        it['Amount'] is num ? it['Amount'] as num : qty * dp,
                      ),
                      style: const TextStyle(
                        color: Color(0xFF2E7D32),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          // Financial box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF241D12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF6B4A1E)),
            ),
            child: Column(
              children: [
                _finRow('Total Material Cost (DP)', _inr(material)),
                _finRow('Wiring & Assembly Labor', _inr(labor)),
                if (totalAdjustment != 0)
                  _finRow('Manual PDF total adjustment', _inr(totalAdjustment)),
                _finRow('Base Panel Cost', _inr(base)),
                if (margin != 0)
                  _finRow('Customer Margin ($margin%)', _inr(adj)),
                const Divider(color: Color(0xFF6B4A1E), height: 16),
                _finRow('GRAND TOTAL', _inr(grand), bold: true),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'GRAND TOTAL AMOUNT IN WORDS',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amountInWords(grand),
                    style: const TextStyle(
                      color: _text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Incomer: ${values['main_incomer_type']} • Starter: ${values['starter_type']} • '
            'Contactors: ${values['contactor_count']} • Busbar: ${values['busbar_required'] == true ? 'YES' : 'NO'}',
            style: GoogleFonts.jetBrainsMono(
              color: _muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _finRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: bold ? _accent : _text,
              fontSize: bold ? 14 : 12,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: bold ? _accent : _text,
              fontSize: bold ? 14 : 12,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _fmtQty(num q) {
    if (q == q.roundToDouble()) return q.round().toString();
    return q.toStringAsPrecision(6).replaceAll(RegExp(r'\.?0+$'), '');
  }
}

const _hStyle = TextStyle(
  color: Color(0xFF9A9CA6),
  fontSize: 10,
  fontWeight: FontWeight.w700,
);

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
  const MaterialLaborCalculator({super.key, this.initialCatalog});

  final List<Map<String, dynamic>>? initialCatalog;

  @override
  State<MaterialLaborCalculator> createState() =>
      _MaterialLaborCalculatorState();
}

class _MaterialLaborCalculatorState extends State<MaterialLaborCalculator> {
  // Theme (executive dark slate palette with Saark industrial orange accent)
  static const _bg = Color(0xFF0F1115);
  static const _panel = Color(0xFF171A21);
  static const _panel2 = Color(0xFF1E222B);
  static const _border = Color(0xFF2B303B);
  static const _text = Color(0xFFECEEF2);
  static const _muted = Color(0xFF98A0B3);
  static const _accent = Color(0xFFF26B2A);
  static const _success = Color(0xFF22C55E);

  // ── Product & Pump ──
  String _productType = 'HYPN';
  String _pumpType = 'Submersible Pump';
  final _hpCtrl = TextEditingController();
  final _flcCtrl = TextEditingController();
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
  String _thermal = 'NO';
  String _humidity = 'NO';

  // ── Wiring ──
  final _inputCableCtrl = TextEditingController(text: '5');
  final _outputWireCtrl = TextEditingController(text: '9');

  // ── Customer Add-ons ──
  String _panelStandEnabled = 'NO';
  final _panelStandCostCtrl = TextEditingController(text: '2000');
  String _lanBmsEnabled = 'NO';
  final _lanBmsCostCtrl = TextEditingController(text: '0');

  // ── Labour Visibility & Override ──
  static const _laborPin = '8520';
  bool _laborUnlocked = false;
  double? _manualLaborOverride;
  final _laborOverrideCtrl = TextEditingController();

  // ── Toolbar / Customer Percentage Criteria ──
  final _marginCtrl = TextEditingController(text: '0');
  double _appliedCustomerMargin = 0;
  bool _customerAmountApplied = false;

  // ── BOM result ──
  List<Map<String, dynamic>> _catalog = [];
  Map<String, dynamic>? _bomResult;
  List<Map<String, dynamic>> _editableBom = [];
  bool _calculating = false;

  @override
  void initState() {
    super.initState();
    final preloaded = widget.initialCatalog;
    if (preloaded != null) {
      _catalog = preloaded;
    } else {
      loadMaterialCatalog().then((c) {
        if (mounted) setState(() => _catalog = c);
      });
    }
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
  static const _vfdMakes = ['Delta', 'Danfoss', 'Schneider', 'Emotron'];
  static const _yesNo = ['NO', 'YES'];
  static const _olrOptions = ['NO', 'YES', 'AUTOMATIC SELECTOR'];
  static const _panelApps = ['DOMESTIC', 'INDUSTRIAL'];
  static const _enclosures = ['INDOOR', 'OUTDOOR', 'RITTAL'];

  @override
  void dispose() {
    _hpCtrl.dispose();
    _flcCtrl.dispose();
    _inputCableCtrl.dispose();
    _outputWireCtrl.dispose();
    _panelStandCostCtrl.dispose();
    _lanBmsCostCtrl.dispose();
    _laborOverrideCtrl.dispose();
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
      return dlcControllerSkuFor(
        productType: _productType,
        thermalProtection: _thermal == 'YES',
        humidityProtection: _humidity == 'YES',
      );
    }
    if (_hp <= 0 || _numPumps < 1) return 'PENDING';
    final safeVfdCount = _numVfds > _numPumps ? _numPumps : _numVfds;
    return hmiControllerSkuFor(
      pumpHp: _hp,
      pumpCount: _numPumps,
      vfdCount: safeVfdCount,
    );
  }

  String get _family {
    if (_sku == 'PENDING') return 'Waiting for pump data';
    final skuNumber = int.tryParse(_sku);
    return skuNumber != null && skuNumber >= 9 ? 'DLC' : 'HMI';
  }
  String get _basis =>
      _numVfds > 0 ? 'Current × number of VFDs' : 'Current × number of pumps';
  String get _ctrlText => _sku == 'PENDING' ? 'Enter Pump HP' : 'SKU $_sku';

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
      _hpCtrl.clear();
      _flcCtrl.clear();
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
      _thermal = 'NO';
      _humidity = 'NO';
      _inputCableCtrl.text = '5';
      _outputWireCtrl.text = '9';
      _panelStandEnabled = 'NO';
      _panelStandCostCtrl.text = '2000';
      _lanBmsEnabled = 'NO';
      _lanBmsCostCtrl.text = '0';
      _laborUnlocked = false;
      _manualLaborOverride = null;
      _laborOverrideCtrl.clear();
      _marginCtrl.text = '0';
      _appliedCustomerMargin = 0;
      _customerAmountApplied = false;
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
      // Customer Add-ons (labor formula for contactors, MCCBs, VFDs & busbar is automatic)
      'panel_stand_enabled': _panelStandEnabled,
      'panel_stand_cost': _panelStandEnabled == 'YES'
          ? _num(_panelStandCostCtrl.text, 0)
          : 0,
      'lan_bms_enabled': _lanBmsEnabled,
      'lan_bms_cost': _lanBmsEnabled == 'YES'
          ? _num(_lanBmsCostCtrl.text, 0)
          : 0,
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
        _manualLaborOverride = null;
        final freshLabor = _num('${result['labor_cost']}', 0);
        _laborOverrideCtrl.text =
            freshLabor == freshLabor.roundToDouble()
                ? freshLabor.toInt().toString()
                : freshLabor.toStringAsFixed(2);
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
    Key? fieldKey,
    required T value,
    required List<T> items,
    required void Function(T?) onChanged,
    String Function(T)? labelOf,
  }) {
    return DropdownButtonFormField<T>(
      key: fieldKey,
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

  double _liveLaborTotal() {
    if (_bomResult == null) return 0;
    if (_manualLaborOverride != null) {
      return (_pyRound2ForUi(_manualLaborOverride!) * 100).round() / 100;
    }
    final values = _bomResult!['values'] as Map<String, dynamic>;
    final storedStand = _num('${values['panel_stand_cost']}', 0);
    final storedBms = _num('${values['lan_bms_cost']}', 0);
    final baseLabor =
        _num('${_bomResult!['labor_cost']}', 0) - storedStand - storedBms;
    final liveStand =
        _panelStandEnabled == 'YES' ? _num(_panelStandCostCtrl.text, 0) : 0.0;
    final liveBms =
        _lanBmsEnabled == 'YES' ? _num(_lanBmsCostCtrl.text, 0) : 0.0;
    return (_pyRound2ForUi(baseLabor + liveStand + liveBms) * 100).round() / 100;
  }

  Future<void> _promptLaborPin() async {
    final unlocked = await showDialog<bool>(
      context: context,
      builder: (_) => const _LaborPinDialog(expectedPin: _laborPin),
    );

    if (unlocked == true && mounted) {
      final currentLabor = _liveLaborTotal();
      setState(() {
        _laborUnlocked = true;
        _laborOverrideCtrl.text =
            currentLabor == currentLabor.roundToDouble()
                ? currentLabor.toInt().toString()
                : currentLabor.toStringAsFixed(2);
      });
    }
  }

  double _liveBaseTotal() {
    if (_bomResult == null) return 0;
    return _liveMaterialTotal() + _liveLaborTotal();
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
      height: 46,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _accent.withValues(alpha: 0.75), width: 1.2),
      ),
      child: Row(
        children: [
          const Icon(Icons.memory_rounded, color: _accent, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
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
    String? hint,
    bool enabled = true,
    List<TextInputFormatter>? formatters,
    VoidCallback? onEdited,
  }) {
    return TextField(
      controller: ctrl,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: formatters,
      style: TextStyle(
        color: enabled ? _text : _muted,
        fontSize: 13,
      ),
      decoration: _inputDeco(hint: hint).copyWith(
        fillColor: enabled ? _panel2 : const Color(0xFF191A1E),
        suffixText: unit,
        suffixStyle: const TextStyle(color: _muted, fontSize: 11),
      ),
      onChanged: (_) => setState(() => onEdited?.call()),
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

  IconData _sectionIcon(String title) {
    final t = title.toLowerCase();
    if (t.contains('product')) return Icons.water_drop_outlined;
    if (t.contains('power')) return Icons.bolt_outlined;
    if (t.contains('panel')) return Icons.settings_outlined;
    if (t.contains('wiring')) return Icons.cable_outlined;
    if (t.contains('add-on') || t.contains('customer')) {
      return Icons.add_box_outlined;
    }
    return Icons.tune_outlined;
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
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF14171D),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(_sectionIcon(title), color: _accent, size: 15),
              ),
              const SizedBox(width: 9),
              Text(
                title.toUpperCase(),
                style: const TextStyle(
                  color: _text,
                  fontSize: 11.5,
                  letterSpacing: 0.9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(color: _border, height: 1),
          ),
          ...rows,
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {bool muted = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _border.withValues(alpha: 0.6))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: _muted, fontSize: 12.5)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: muted ? _muted : _text,
                fontSize: 12.5,
                fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvLast(String label, String value, {Color? valueColor, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: bold ? _text : _muted,
              fontSize: 12.5,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: valueColor ?? (bold ? _text : const Color(0xFFC5CBD8)),
                fontSize: 12.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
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
    IconData? icon,
    required VoidCallback onTap,
  }) {
    final child = icon == null
        ? Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          );
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: primary ? _accent : _panel2,
        foregroundColor: primary ? Colors.white : _text,
        elevation: primary ? 2 : 0,
        side: BorderSide(color: primary ? _accent : _border),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: child,
    );
  }

  Widget _card({required Widget child, EdgeInsets? padding}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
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
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF171A21), Color(0xFF1C2029)],
                ),
                border: Border(
                  bottom: BorderSide(color: _border),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: _accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.electrical_services_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'SAARK EXPLORATION PRIVATE LIMITED',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _text,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  Text(
                                    'Sales & Marketing  ›  Control Panel Quotation Engine',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _catalog.isEmpty
                              ? _panel2
                              : _success.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _catalog.isEmpty
                                ? _border
                                : _success.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _catalog.isEmpty ? _muted : _success,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _catalog.isEmpty
                                  ? 'Loading catalog…'
                                  : '${_catalog.length} SKUs ready',
                              style: TextStyle(
                                color: _catalog.isEmpty ? _muted : _success,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // ── Body ──
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 22, 24, 32),
                    children: [
                      // Toolbar
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Material & Labor Calculator',
                                style: TextStyle(
                                  color: _text,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Configure pump specifications to compute dynamic BOM, switchgear & pricing',
                                style: TextStyle(color: _muted, fontSize: 12.5),
                              ),
                            ],
                          ),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 200,
                                child: _dropdown<String>(
                                  value: 'Customer (0%)',
                                  items: const [
                                    'Customer (0%)',
                                    'Customer A (5%)',
                                  ],
                                  onChanged: (_) {},
                                ),
                              ),
                              _actionButton(
                                'Customer',
                                icon: Icons.person_add_outlined,
                                onTap: () =>
                                    _toast('Customer add — coming soon'),
                              ),
                              _actionButton(
                                'Price List',
                                icon: Icons.upload_file_outlined,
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
                          final wide = constraints.maxWidth > 940;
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
                      const SizedBox(height: 18),
                      // Actions Bar
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: _panel,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _border),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _actionButton(
                              'Reset',
                              icon: Icons.refresh_rounded,
                              onTap: _reset,
                            ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                _actionButton(
                                  'Download BOM in PDF',
                                  icon: Icons.picture_as_pdf_outlined,
                                  onTap: () =>
                                      _toast('PDF export — coming soon'),
                                ),
                                _actionButton(
                                  'Download BOM in Excel',
                                  icon: Icons.table_chart_outlined,
                                  onTap: () =>
                                      _toast('Excel export — coming soon'),
                                ),
                                _actionButton(
                                  _calculating
                                      ? 'Calculating…'
                                      : 'Calculate BOM',
                                  icon: Icons.calculate_outlined,
                                  primary: true,
                                  onTap: _calculating ? () {} : _runBom,
                                ),
                              ],
                            ),
                          ],
                        ),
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
                  hint: 'Enter HP',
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
                  hint: 'Auto if blank',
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
                  fieldKey: ValueKey('pump-dd-$_numPumps-$_numVfds'),
                  value: _numPumps,
                  items: List.generate(6, (i) => i + 1),
                  onChanged: (v) {
                    _numPumps = v!;
                    if (_numVfds > _numPumps) _numVfds = _numPumps;
                  },
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Number of VFDs'),
                _dropdown<int>(
                  fieldKey: ValueKey('vfd-dd-$_numPumps-$_numVfds'),
                  value: _numVfds,
                  items: List.generate(7, (i) => i),
                  onChanged: (v) {
                    _numVfds = v!;
                    if (_numVfds > _numPumps) _numPumps = _numVfds;
                  },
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
          _section('Customer Add-ons', [
            _dropdownField(
              'Panel stand required',
              _panelStandEnabled,
              _yesNo,
              (v) {
                _panelStandEnabled = v!;
                _manualLaborOverride = null;
              },
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('Panel stand amount', unit: '₹'),
                _numberField(
                  _panelStandCostCtrl,
                  hint: _panelStandEnabled == 'YES'
                      ? 'Enter amount (e.g. 2000)'
                      : 'Select YES to enter amount',
                  enabled: _panelStandEnabled == 'YES',
                  formatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onEdited: () => _manualLaborOverride = null,
                ),
              ],
            ),
            _dropdownField(
              'LAN + BMS required',
              _lanBmsEnabled,
              _yesNo,
              (v) {
                _lanBmsEnabled = v!;
                _manualLaborOverride = null;
              },
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('LAN + BMS amount', unit: '₹'),
                _numberField(
                  _lanBmsCostCtrl,
                  hint: _lanBmsEnabled == 'YES'
                      ? 'Enter amount'
                      : 'Select YES to enter amount',
                  enabled: _lanBmsEnabled == 'YES',
                  formatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onEdited: () => _manualLaborOverride = null,
                ),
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

  Widget _kpiTile(String label, String value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: _panel2,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: _border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 13, color: _muted),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 10.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    final values = _bomResult?['values'] as Map<dynamic, dynamic>?;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const Icon(Icons.insights_rounded, color: _accent, size: 17),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LIVE SIZING SUMMARY',
                      style: TextStyle(
                        color: _text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      'Updates instantly as you change readings',
                      style: TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Controller hero banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  _accent.withValues(alpha: 0.18),
                  _accent.withValues(alpha: 0.05),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _accent.withValues(alpha: 0.55)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CONTROLLER',
                        style: TextStyle(
                          color: _accent,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _ctrlText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _panel.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      _family,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 3-KPI strip
          Row(
            children: [
              _kpiTile('Power', _kwText, Icons.speed_rounded),
              const SizedBox(width: 8),
              _kpiTile('Pump FLC', '${_formatNum(_flc)} A', Icons.bolt_rounded),
              const SizedBox(width: 8),
              _kpiTile('Total A', '${_formatNum(_totalCurrent)} A', Icons.electric_meter_outlined),
            ],
          ),
          const SizedBox(height: 12),
          _kv('Current basis', _basis),
          const SizedBox(height: 6),
          const Text(
            'SELECTION CRITERIA',
            style: TextStyle(
              color: _muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 4),
          if (values != null) ...[
            _kvLast('Main incomer', '${values['main_incomer_type']}'),
            _kvLast(
              'Individual breaker',
              '${values['individual_breaker_type']} (${values['individual_breaker_count']} Nos)',
            ),
            _kvLast(
              'Starter & contactors',
              '${values['starter_type']} (${values['contactor_count']} Contactors)',
            ),
            _kvLast(
              'CT coil rating',
              '${values['ct_coil_rating']} A (${values['ct_coil_count']} Nos)',
            ),
            if (values['olr_count'] is num && (values['olr_count'] as num) > 0)
              _kvLast(
                'OLR target current',
                '${_formatNum((values['olr_target_current'] as num).toDouble())} A (${values['olr_count']} Nos)',
              ),
            _kvLast(
              'Busbar required',
              values['busbar_required'] == true ? 'YES' : 'NO',
              valueColor: values['busbar_required'] == true ? _accent : _muted,
              bold: values['busbar_required'] == true,
            ),
            const Divider(color: _border, height: 18),
            _kvLast(
              'Grand total',
              _inr(_grandTotal()),
              valueColor: _success,
              bold: true,
            ),
          ] else ...[
            _kvLast('Main incomer', 'from BOM engine'),
            _kvLast(
              'Individual breaker',
              _flc >= 60 ? 'MCCB (≥ 60 A)' : 'MCB (< 60 A)',
            ),
            _kvLast('Starter & contactors', 'from BOM engine'),
            _kvLast('CT coil rating', _flc >= 25 ? '60 A' : '30 A'),
            _kvLast('Busbar required', 'from BOM engine'),
            const Divider(color: _border, height: 18),
            _kvLast('Grand total', 'Calculate BOM to view'),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _panel2,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border.withValues(alpha: 0.7)),
            ),
            child: Text(
              'Controller, breaker, CT, OLR and busbar criteria match the active workbook formulas. Prices pull directly from FINAL UPDATE SHEET PRICE.',
              style: GoogleFonts.jetBrainsMono(
                color: _muted,
                fontSize: 10.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _grandTotal() {
    final base = _liveBaseTotal();
    final margin = _customerAmountApplied ? _appliedCustomerMargin : 0;
    return ((base * (1 + margin / 100)) * 100).round() / 100;
  }

  void _applyCustomerPercentage() {
    final parsed = _num(_marginCtrl.text, 0);
    setState(() {
      _appliedCustomerMargin = parsed;
      _customerAmountApplied = true;
    });
  }

  Widget _bomResultsCard() {
    final bom = _editableBom.isNotEmpty
        ? _editableBom
        : (_bomResult!['bom'] as List).cast<Map<String, dynamic>>();
    final values = _bomResult!['values'] as Map<String, dynamic>;
    final material = _liveMaterialTotal();
    final base = _liveBaseTotal();
    final totalAdjustment = _num('${_bomResult!['total_adjustment']}', 0);
    final grand = ((base) * 100).round() / 100;
    final customerAdj = ((grand * _appliedCustomerMargin / 100) * 100).round() / 100;
    final finalCustomerAmount = ((grand + customerAdj) * 100).round() / 100;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: _accent,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'BILL OF MATERIALS',
                    style: TextStyle(
                      color: _text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _panel2,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _border),
                ),
                child: Text(
                  '${bom.length} items',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF1E222B),
              borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
              border: Border(bottom: BorderSide(color: _accent, width: 1.5)),
            ),
            child: const Row(
              children: [
                SizedBox(width: 34, child: Text('#', style: _hStyle)),
                SizedBox(width: 62, child: Text('SKU', style: _hStyle)),
                Expanded(flex: 4, child: Text('ITEM NAME', style: _hStyle)),
                Expanded(child: Text('QTY', style: _hStyle, textAlign: TextAlign.right)),
                Expanded(child: Text('UNIT DP', style: _hStyle, textAlign: TextAlign.right)),
                Expanded(child: Text('TOTAL DP', style: _hStyle, textAlign: TextAlign.right)),
              ],
            ),
          ),
          ...List.generate(bom.length, (i) {
            final it = bom[i];
            final qty = _num('${it['Qty']}', 0);
            final dp = _num('${it['DP']}', 0);
            final zebra = i.isOdd;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: zebra ? const Color(0xFF14171E) : Colors.transparent,
                border: const Border(
                  bottom: BorderSide(color: Color(0xFF232731)),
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
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        _fmtQty(qty),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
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
                      style: const TextStyle(
                        color: _text,
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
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
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: _success,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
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
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1A1E27), Color(0xFF151921)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _accent.withValues(alpha: 0.45)),
            ),
            child: Column(
              children: [
                _finRow('Total Material Cost (DP)', _inr(material)),
                if (!_laborUnlocked)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _promptLaborPin,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: _accent,
                        ),
                        label: const Text(
                          'Show Labour Charges',
                          style: TextStyle(
                            color: _accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Labour Charges',
                              style: TextStyle(
                                color: _text,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () =>
                                  setState(() => _laborUnlocked = false),
                              borderRadius: BorderRadius.circular(4),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.visibility_off_outlined,
                                      size: 13,
                                      color: _muted,
                                    ),
                                    SizedBox(width: 3),
                                    Text(
                                      'Hide',
                                      style: TextStyle(
                                        color: _muted,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(
                          width: 140,
                          child: TextField(
                            controller: _laborOverrideCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.]'),
                              ),
                            ],
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: _inputDeco(hint: '0').copyWith(
                              isDense: true,
                              prefixText: '₹ ',
                              prefixStyle: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                            ),
                            onChanged: (value) {
                              setState(() {
                                _manualLaborOverride =
                                    double.tryParse(value.trim()) ?? 0;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                if (totalAdjustment != 0)
                  _finRow('Manual PDF total adjustment', _inr(totalAdjustment)),
                _finRow('Base Panel Cost', _inr(base)),
                const Divider(color: _border, height: 18),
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
                const Divider(color: _border, height: 24),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'CUSTOMER PERCENTAGE CRITERIA',
                    style: TextStyle(
                      color: _accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _marginCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        style: const TextStyle(color: _text, fontSize: 13),
                        decoration: _inputDeco(hint: 'Enter percentage (e.g. 10)')
                            .copyWith(
                              suffixText: '%',
                              suffixStyle: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        onSubmitted: (_) => _applyCustomerPercentage(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _actionButton(
                      'Show Amount',
                      primary: true,
                      onTap: _applyCustomerPercentage,
                    ),
                  ],
                ),
                if (_customerAmountApplied) ...[
                  const SizedBox(height: 12),
                  _finRow(
                    'Customer Percentage (${_formatNum(_appliedCustomerMargin)}%)',
                    _inr(customerAdj),
                  ),
                  const Divider(color: _border, height: 16),
                  _finRow(
                    'FINAL AMOUNT (WITH CUSTOMER %)',
                    _inr(finalCustomerAmount),
                    bold: true,
                  ),
                  const SizedBox(height: 6),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'FINAL AMOUNT IN WORDS',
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
                      amountInWords(finalCustomerAmount),
                      style: const TextStyle(
                        color: _text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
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

/// Dedicated StatefulWidget so its TextEditingController is disposed strictly
/// after the dialog exit animation completes.
class _LaborPinDialog extends StatefulWidget {
  const _LaborPinDialog({required this.expectedPin});

  final String expectedPin;

  @override
  State<_LaborPinDialog> createState() => _LaborPinDialogState();
}

class _LaborPinDialogState extends State<_LaborPinDialog> {
  final _pinCtrl = TextEditingController();
  String? _errorText;
  bool _obscurePin = false;

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_pinCtrl.text.trim() == widget.expectedPin) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _errorText = 'Invalid PIN');
    }
  }

  @override
  Widget build(BuildContext context) {
    const panel = Color(0xFF171A21);
    const panel2 = Color(0xFF1E222B);
    const border = Color(0xFF2B303B);
    const text = Color(0xFFECEEF2);
    const muted = Color(0xFF98A0B3);
    const accent = Color(0xFFF26B2A);

    return AlertDialog(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: border),
      ),
      title: const Row(
        children: [
          Icon(Icons.lock_outline, color: accent, size: 18),
          SizedBox(width: 8),
          Text(
            'Enter PIN',
            style: TextStyle(
              color: text,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      content: TextField(
        controller: _pinCtrl,
        autofocus: true,
        obscureText: _obscurePin,
        maxLength: 4,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(
          color: text,
          fontSize: 16,
          letterSpacing: 4,
        ),
        decoration: InputDecoration(
          hintText: '4-digit PIN',
          hintStyle: const TextStyle(color: muted, fontSize: 13),
          counterText: '',
          errorText: _errorText,
          filled: true,
          fillColor: panel2,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: accent, width: 2),
          ),
          suffixIcon: IconButton(
            icon: Icon(
              _obscurePin
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              color: muted,
              size: 18,
            ),
            tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
            onPressed: () => setState(() => _obscurePin = !_obscurePin),
          ),
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', style: TextStyle(color: muted)),
        ),
        OutlinedButton(
          onPressed: _submit,
          style: OutlinedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
            side: const BorderSide(color: accent),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: const Text(
            'Unlock',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

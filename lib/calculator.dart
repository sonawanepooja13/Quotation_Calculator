import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class Calculator extends StatefulWidget {
  const Calculator({super.key});

  @override
  State<Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<Calculator> {
  // Theme constants matching saark_erp_mobile design system
  static const _bg = Color(0xFF141518);
  static const _panel = Color(0xFF1C1D21);
  static const _panelAlt = Color(0xFF222327);
  static const _border = Color(0xFF383A40);
  static const _accent = Color(0xFFF15A24);
  static const _textPrimary = Colors.white;
  static const _textSecondary = Color(0xFF8E9297);

  String _display = '0';
  String _expression = '';
  double? _firstOperand;
  String? _pendingOperator;
  bool _shouldResetDisplay = false;

  void _onDigit(String digit) {
    setState(() {
      if (_shouldResetDisplay || _display == '0') {
        _display = digit;
        _shouldResetDisplay = false;
      } else {
        _display += digit;
      }
      _updateExpression();
    });
  }

  void _onDecimal() {
    setState(() {
      if (_shouldResetDisplay) {
        _display = '0.';
        _shouldResetDisplay = false;
      } else if (!_display.contains('.')) {
        _display += '.';
      }
      _updateExpression();
    });
  }

  void _updateExpression() {
    if (_pendingOperator == null) {
      _expression = _display;
    } else {
      _expression = '${_formatNumber(_firstOperand!)} $_pendingOperator $_display';
    }
  }

  void _onOperator(String op) {
    final value = double.tryParse(_display);
    if (value == null) return;

    setState(() {
      if (_pendingOperator != null && !_shouldResetDisplay) {
        _equals();
      }
      _firstOperand = value;
      _pendingOperator = op;
      _shouldResetDisplay = true;
      _expression = '${_formatNumber(value)} $op';
    });
  }

  void _equals() {
    if (_pendingOperator == null || _firstOperand == null) return;

    final secondOperand = double.tryParse(_display);
    if (secondOperand == null) return;

    double result;
    switch (_pendingOperator) {
      case '+':
        result = _firstOperand! + secondOperand;
        break;
      case '-':
        result = _firstOperand! - secondOperand;
        break;
      case '×':
        result = _firstOperand! * secondOperand;
        break;
      case '÷':
        if (secondOperand == 0) {
          _display = 'Error';
          _reset();
          return;
        }
        result = _firstOperand! / secondOperand;
        break;
      default:
        return;
    }

    setState(() {
      _display = _formatNumber(result);
      _expression = '${_formatNumber(_firstOperand!)} $_pendingOperator ${_formatNumber(secondOperand)} =';
      _firstOperand = null;
      _pendingOperator = null;
      _shouldResetDisplay = true;
    });
  }

  void _clear() {
    setState(() {
      _display = '0';
      _expression = '';
      _firstOperand = null;
      _pendingOperator = null;
      _shouldResetDisplay = false;
    });
  }

  void _reset() {
    _display = '0';
    _expression = '';
    _firstOperand = null;
    _pendingOperator = null;
    _shouldResetDisplay = false;
  }

  void _backspace() {
    setState(() {
      if (_display.length > 1) {
        _display = _display.substring(0, _display.length - 1);
      } else {
        _display = '0';
      }
      _updateExpression();
    });
  }

  void _toggleSign() {
    setState(() {
      if (_display == '0') return;
      if (_display.startsWith('-')) {
        _display = _display.substring(1);
      } else {
        _display = '-$_display';
      }
      _updateExpression();
    });
  }

  void _percent() {
    final value = double.tryParse(_display);
    if (value == null) return;
    setState(() {
      _display = _formatNumber(value / 100);
      _updateExpression();
    });
  }

  String _formatNumber(double value) {
    if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsPrecision(10).replaceAll(RegExp(r'\.?0+$'), '');
  }

  Widget _buildButton(
    String label,
    VoidCallback onTap, {
    Color? backgroundColor,
    Color? borderColor,
    Color? foregroundColor,
    double fontSize = 20,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: backgroundColor ?? _panel,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: onTap,
            child: Container(
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: borderColor ?? _border),
              ),
              child: Text(
                label,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                  color: foregroundColor ?? _textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOperatorButton(String label, VoidCallback onTap,
      {bool filled = false}) {
    return _buildButton(
      label,
      onTap,
      backgroundColor: filled ? _accent : _panelAlt,
      borderColor: _accent,
      foregroundColor: filled ? Colors.white : _accent,
    );
  }

  Widget _buildRow(List<Widget> children) {
    return Row(children: children);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  // Header strip matching ERP style
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: _panel,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 34,
                          color: _accent,
                        ),
                        const SizedBox(width: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            'CALCULATOR',
                            style: GoogleFonts.jetBrainsMono(
                              color: _accent,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Display
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: _panel,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox(
                          height: 22,
                          child: Text(
                            _expression,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 14,
                              color: _textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 64,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              _display,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 56,
                                fontWeight: FontWeight.w700,
                                color: _textPrimary,
                                letterSpacing: -1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Buttons
                  _buildRow([
                    _buildButton('AC', _clear,
                        backgroundColor: _accent,
                        borderColor: _accent,
                        foregroundColor: Colors.white,
                        fontSize: 18),
                    _buildButton('±', _toggleSign, fontSize: 18),
                    _buildButton('%', _percent, fontSize: 18),
                    _buildOperatorButton('÷', () => _onOperator('÷')),
                  ]),
                  _buildRow([
                    _buildButton('7', () => _onDigit('7')),
                    _buildButton('8', () => _onDigit('8')),
                    _buildButton('9', () => _onDigit('9')),
                    _buildOperatorButton('×', () => _onOperator('×')),
                  ]),
                  _buildRow([
                    _buildButton('4', () => _onDigit('4')),
                    _buildButton('5', () => _onDigit('5')),
                    _buildButton('6', () => _onDigit('6')),
                    _buildOperatorButton('-', () => _onOperator('-')),
                  ]),
                  _buildRow([
                    _buildButton('1', () => _onDigit('1')),
                    _buildButton('2', () => _onDigit('2')),
                    _buildButton('3', () => _onDigit('3')),
                    _buildOperatorButton('+', () => _onOperator('+')),
                  ]),
                  _buildRow([
                    _buildButton('0', () => _onDigit('0')),
                    _buildButton('.', _onDecimal),
                    _buildButton('⌫', _backspace, fontSize: 18),
                    _buildButton('=', _equals,
                        backgroundColor: _accent,
                        borderColor: _accent,
                        foregroundColor: Colors.white),
                  ]),
                  const Spacer(flex: 3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

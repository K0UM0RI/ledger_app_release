import 'package:flutter/material.dart';
import '../theme/ledger_theme.dart';

class QuickCalculatorController {
  double accumulatedTotal = 0.0;
  bool hasAccumulated = false;
  String pendingOperator = '+';
  String currentInput = '';

  void reset() {
    accumulatedTotal = 0.0;
    hasAccumulated = false;
    pendingOperator = '+';
    currentInput = '';
  }
}

class QuickCalculatorTab extends StatefulWidget {
  final bool isDark;
  final QuickCalculatorController controller;
  final void Function(String formattedAmount, bool initialIsGiving) onValidate;

  const QuickCalculatorTab({
    super.key,
    required this.isDark,
    required this.controller,
    required this.onValidate,
  });

  @override
  State<QuickCalculatorTab> createState() => _QuickCalculatorTabState();
}

class _QuickCalculatorTabState extends State<QuickCalculatorTab> {
  static const int _maxCalcInputLength = 12;

  QuickCalculatorController get _c => widget.controller;

  bool get _isPendingDivideByZero {
    if (!_c.hasAccumulated || _c.pendingOperator != '÷') return false;
    final inputVal = double.tryParse(_c.currentInput);
    return inputVal != null && inputVal == 0;
  }

  void _showDivideByZeroSnackBar() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Cannot divide by zero."),
        backgroundColor: LedgerColors.nothingRed,
      ),
    );
  }

  double get _liveTotal {
    final inputVal = double.tryParse(_c.currentInput);
    if (!_c.hasAccumulated) {
      final val = inputVal ?? 0.0;
      return val.isFinite ? val : 0.0;
    }
    if (inputVal == null) {
      return _c.accumulatedTotal.isFinite ? _c.accumulatedTotal : 0.0;
    }
    final double result;
    switch (_c.pendingOperator) {
      case '+':
        result = _c.accumulatedTotal + inputVal;
      case '-':
        result = _c.accumulatedTotal - inputVal;
      case '×':
        result = _c.accumulatedTotal * inputVal;
      case '÷':
        result = inputVal == 0
            ? _c.accumulatedTotal
            : _c.accumulatedTotal / inputVal;
      default:
        result = _c.accumulatedTotal;
    }
    return result.isFinite ? result : _c.accumulatedTotal;
  }

  String _formatCalcNumber(double val) {
    if (!val.isFinite) return '0';
    if (val.abs() < 1e15 && val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  void _onCalcKeyPress(String key) {
    setState(() {
      if (key == 'C') {
        _c.reset();
        return;
      }
      if (key == '⌫') {
        if (_c.currentInput.isNotEmpty) {
          _c.currentInput =
              _c.currentInput.substring(0, _c.currentInput.length - 1);
        }
        return;
      }
      if (key == '+/-') {
        if (_c.currentInput.isNotEmpty && _c.currentInput != '0') {
          if (_c.currentInput.startsWith('-')) {
            _c.currentInput = _c.currentInput.substring(1);
          } else {
            _c.currentInput = '-${_c.currentInput}';
          }
        } else if (_c.hasAccumulated) {
          _c.accumulatedTotal = -_c.accumulatedTotal;
        }
        return;
      }

      const operators = ['+', '-', '×', '÷'];
      if (operators.contains(key)) {
        if (_isPendingDivideByZero) {
          _showDivideByZeroSnackBar();
          return;
        }
        if (!_c.hasAccumulated && _c.currentInput.isEmpty) {
          if (key == '-') {
            _c.currentInput = '-';
          }
          return;
        }
        if (_c.currentInput.isNotEmpty && _c.currentInput != '-') {
          _c.accumulatedTotal = _liveTotal;
          _c.hasAccumulated = true;
          _c.currentInput = '';
          _c.pendingOperator = key;
          return;
        }
        if (_c.hasAccumulated && _c.currentInput.isEmpty) {
          _c.pendingOperator = key;
          return;
        }
        return;
      }

      if (key == '.') {
        if (_c.currentInput.contains('.')) return;
        if (_c.currentInput.length >= _maxCalcInputLength) return;
        if (_c.currentInput.isEmpty || _c.currentInput == '-') {
          _c.currentInput += '0.';
        } else {
          _c.currentInput += '.';
        }
        return;
      }

      // Digit 0-9 (capped to avoid double overflow)
      if (_c.currentInput.length >= _maxCalcInputLength) return;
      if (_c.currentInput == '0') {
        _c.currentInput = key;
      } else {
        _c.currentInput += key;
      }
    });
  }

  void _validateCalculatorAmount() {
    if (_isPendingDivideByZero) {
      _showDivideByZeroSnackBar();
      return;
    }
    final result = _liveTotal;
    if (!result.isFinite || result == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Calculate a non-zero amount first."),
          backgroundColor: LedgerColors.nothingRed,
        ),
      );
      return;
    }

    final formattedAmt = _formatCalcNumber(result.abs());
    final initialIsGiving = result < 0;
    widget.onValidate(formattedAmt, initialIsGiving);
  }

  Widget _buildCalcButton(
    String label, {
    Color? textColor,
    Color? bgColor,
    double fontSize = 28,
    int flex = 1,
  }) {
    final defaultBg =
        widget.isDark ? const Color(0xFF171717) : Colors.grey[200]!;
    final defaultText = widget.isDark ? Colors.white : Colors.black87;

    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(6.0),
        child: SizedBox.expand(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: bgColor ?? defaultBg,
              foregroundColor: textColor ?? defaultText,
              elevation: 0,
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(40),
              ),
            ),
            onPressed: () => _onCalcKeyPress(label),
            child: Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                color: textColor ?? defaultText,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final liveResult = _liveTotal;
    final totalText = "${liveResult.toStringAsFixed(2)} MAD";
    final currentStepText = !_c.hasAccumulated
        ? (_c.currentInput.isEmpty ? "0" : _c.currentInput)
        : "${_c.pendingOperator} ${_c.currentInput.isEmpty ? '' : _c.currentInput}";

    final accentRed = colors.accent;
    const opGreen = Color(0xFF4CAF50);
    final opBg = widget.isDark ? const Color(0xFF1F1F1F) : Colors.grey[300]!;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        children: [
          Expanded(
            flex: 3,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Text(
                      totalText,
                      style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w600,
                        color: liveResult < 0 ? accentRed : colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    currentStepText,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w500,
                      color: opGreen,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(color: colors.border, height: 20, thickness: 1),
          Expanded(
            flex: 7,
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton(
                        'C',
                        textColor: accentRed,
                        bgColor: opBg,
                        fontSize: 26,
                      ),
                      _buildCalcButton(
                        '+/-',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 24,
                      ),
                      _buildCalcButton(
                        '⌫',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 26,
                      ),
                      _buildCalcButton(
                        '÷',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 34,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('7'),
                      _buildCalcButton('8'),
                      _buildCalcButton('9'),
                      _buildCalcButton(
                        '×',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 32,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('4'),
                      _buildCalcButton('5'),
                      _buildCalcButton('6'),
                      _buildCalcButton(
                        '-',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 36,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('1'),
                      _buildCalcButton('2'),
                      _buildCalcButton('3'),
                      _buildCalcButton(
                        '+',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 32,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('0', flex: 2),
                      _buildCalcButton('.', fontSize: 32),
                      Expanded(
                        flex: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(6.0),
                          child: SizedBox.expand(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accentRed,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(40),
                                ),
                              ),
                              onPressed: _validateCalculatorAmount,
                              child: const Icon(
                                Icons.check,
                                size: 32,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

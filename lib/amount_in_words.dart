String formatRupees(num amount) {
  final rounded = (amount * 100).round() / 100;
  final negative = rounded < 0;
  var value = rounded.abs().toStringAsFixed(rounded % 1 == 0 ? 0 : 2);

  var integerPart = value;
  var decimalPart = '';
  final decimalIndex = value.indexOf('.');
  if (decimalIndex >= 0) {
    integerPart = value.substring(0, decimalIndex);
    decimalPart = value.substring(decimalIndex);
  }

  String grouped;
  if (integerPart.length <= 3) {
    grouped = integerPart;
  } else {
    final lastThree = integerPart.substring(integerPart.length - 3);
    var prefix = integerPart.substring(0, integerPart.length - 3);
    final prefixGroups = <String>[];
    while (prefix.length > 2) {
      prefixGroups.insert(0, prefix.substring(prefix.length - 2));
      prefix = prefix.substring(0, prefix.length - 2);
    }
    if (prefix.isNotEmpty) prefixGroups.insert(0, prefix);
    grouped = '${prefixGroups.join(',')},$lastThree';
  }

  return 'Rs. ${negative ? '-' : ''}$grouped$decimalPart';
}

String amountInWords(num amount) {
  final totalPaise = (amount.abs() * 100).round();
  final rupees = totalPaise ~/ 100;
  final paise = totalPaise % 100;
  final prefix = amount < 0 ? 'Minus ' : '';
  final rupeeWords = _integerInWords(rupees);
  final paiseWords = paise == 0 ? '' : ' and ${_underThousand(paise)} Paise';

  return '${prefix}Rupees $rupeeWords$paiseWords Only';
}

String _integerInWords(int value) {
  if (value == 0) return 'Zero';
  if (value >= 10000000) {
    return '${_integerInWords(value ~/ 10000000)} Crore'
        '${value % 10000000 == 0 ? '' : ' ${_integerInWords(value % 10000000)}'}';
  }
  if (value >= 100000) {
    return '${_integerInWords(value ~/ 100000)} Lakh'
        '${value % 100000 == 0 ? '' : ' ${_integerInWords(value % 100000)}'}';
  }
  if (value >= 1000) {
    return '${_integerInWords(value ~/ 1000)} Thousand'
        '${value % 1000 == 0 ? '' : ' ${_underThousand(value % 1000)}'}';
  }
  return _underThousand(value);
}

String _underThousand(int value) {
  const ones = [
    'Zero',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];
  const tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];

  if (value < 20) return ones[value];
  if (value < 100) {
    final remainder = value % 10;
    return '${tens[value ~/ 10]}${remainder == 0 ? '' : ' ${ones[remainder]}'}';
  }

  final remainder = value % 100;
  return '${ones[value ~/ 100]} Hundred'
      '${remainder == 0 ? '' : ' ${_underThousand(remainder)}'}';
}

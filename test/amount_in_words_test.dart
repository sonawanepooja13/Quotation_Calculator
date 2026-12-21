import 'package:calculator_app/amount_in_words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats Indian rupees and paise in words', () {
    expect(
      amountInWords(123456.78),
      'Rupees One Lakh Twenty Three Thousand Four Hundred Fifty Six '
      'and Seventy Eight Paise Only',
    );
    expect(amountInWords(25000000), 'Rupees Two Crore Fifty Lakh Only');
    expect(amountInWords(0), 'Rupees Zero Only');
  });

  test('rounds to paise and handles negative amounts', () {
    expect(amountInWords(19.999), 'Rupees Twenty Only');
    expect(amountInWords(-1.5), 'Minus Rupees One and Fifty Paise Only');
  });

  test('formats rupee prices with Indian digit grouping', () {
    expect(formatRupees(9500), 'Rs. 9,500');
    expect(formatRupees(95000), 'Rs. 95,000');
    expect(formatRupees(950000), 'Rs. 9,50,000');
    expect(formatRupees(1234567), 'Rs. 12,34,567');
    expect(formatRupees(1234567.48), 'Rs. 12,34,567.48');
    expect(formatRupees(-9500), 'Rs. -9,500');
  });
}

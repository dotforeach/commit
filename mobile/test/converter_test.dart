import 'package:commit_mobile/core/money/converter.dart';
import 'package:flutter_test/flutter_test.dart';

Quote q(String b, String qt, double r, {String type = 'official', bool manual = false, String date = '2026-01-01'}) => Quote(base: b, quote: qt, rateType: type, rate: r, date: date, manual: manual);

void main() {
  test('balboa a la par, inversa y pivote por USD', () {
    final c = Converter([q('USD', 'EUR', 0.9), q('USD', 'COP', 4000)]);
    expect(c.convert('10', 'PAB', 'USD'), '10');
    expect(c.convert('9', 'EUR', 'USD'), '10');
    expect(c.convert('0.9', 'EUR', 'COP'), '4000');
    expect(c.convert('1', 'EUR', 'JPY'), isNull);
  });

  test('la cotización manual gana a la pública, y el tipo preferido de USD/ARS', () {
    final c = Converter([q('USD', 'ARS', 1000, type: 'official'), q('USD', 'ARS', 1200, type: 'mep'), q('USD', 'ARS', 1500, manual: true, type: 'blue')], usdRateType: 'mep');
    expect(c.rate('USD', 'ARS'), 1500);
    final p = Converter([q('USD', 'ARS', 1000, type: 'official'), q('USD', 'ARS', 1200, type: 'mep')], usdRateType: 'mep');
    expect(p.rate('USD', 'ARS'), 1200);
  });
}

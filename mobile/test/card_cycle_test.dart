import 'package:commit_mobile/core/card_cycle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('una compra hasta el cierre entra en el resumen del mes; después, en el siguiente', () {
    expect(statementMonthOf('2026-11-25', 25), '2026-11');
    expect(statementMonthOf('2026-11-26', 25), '2026-12');
    expect(statementMonthOf('2026-12-31', 25), '2027-01');
    expect(statementMonthOf('2026-02-28', 30), '2026-02');
  });

  test('ciclo: desde el día siguiente al cierre anterior; vence el primer vencimiento posterior', () {
    var c = cycleFor('2026-11', 25, 5);
    expect([c.start, c.closing, c.due], ['2026-10-26', '2026-11-25', '2026-12-05']);
    c = cycleFor('2026-03', 3, 20);
    expect([c.start, c.closing, c.due], ['2026-02-04', '2026-03-03', '2026-03-20']);
    c = cycleFor('2026-03', 31, 10);
    expect([c.start, c.closing, c.due], ['2026-03-01', '2026-03-31', '2026-04-10']);
  });

  test('cuotas: una por resumen desde el de la compra', () {
    expect(installmentMonths('2026-11-20', 25, 3), ['2026-11-01', '2026-12-01', '2027-01-01']);
    expect(installmentMonths('2026-11-28', 25, 2), ['2026-12-01', '2027-01-01']);
  });

  test('reparto: iguales y la última absorbe los centavos', () {
    expect(splitInstallments('100000', 3), ['33333.33', '33333.33', '33333.34']);
    expect(splitInstallments('90', 3), ['30', '30', '30']);
    expect(splitInstallments('10.5', 2), ['5.25', '5.25']);
  });
}

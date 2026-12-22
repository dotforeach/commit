/// Ciclo de la tarjeta de crédito (port de `card-cycle.ts`). Una compra entra en el resumen que cierra
/// en su mes si es hasta el día de cierre; si no, en el siguiente.
String _pad(int n) => n.toString().padLeft(2, '0');
int _daysIn(int y, int m) => DateTime.utc(y, m + 1, 0).day;
String _iso(int y, int m, int d) => '${y.toString().padLeft(4, '0')}-${_pad(m)}-${_pad(d)}';

(int, int) _shift(int y, int m, int delta) {
  final t = y * 12 + (m - 1) + delta;
  return (t ~/ 12, t % 12 + 1);
}

String closingDate(int year, int month, int closingDay) => _iso(year, month, closingDay < _daysIn(year, month) ? closingDay : _daysIn(year, month));

/// Mes del resumen ("YYYY-MM") en el que entra un consumo de esa fecha.
String statementMonthOf(String date, int closingDay) {
  final y = int.parse(date.substring(0, 4));
  final m = int.parse(date.substring(5, 7));
  if (date.compareTo(closingDate(y, m, closingDay)) <= 0) return '${y.toString().padLeft(4, '0')}-${_pad(m)}';
  final (ny, nm) = _shift(y, m, 1);
  return '${ny.toString().padLeft(4, '0')}-${_pad(nm)}';
}

class Cycle {
  const Cycle(this.month, this.start, this.closing, this.due);
  final String month;
  final String start;
  final String closing;
  final String due;
}

/// Ciclo del resumen que cierra en [month]. El vencimiento es el primer [dueDay] posterior al cierre.
Cycle cycleFor(String month, int closingDay, int dueDay) {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final closing = closingDate(y, m, closingDay);
  final (py, pm) = _shift(y, m, -1);
  final prevClosing = closingDate(py, pm, closingDay);
  final start = DateTime.parse('${prevClosing}T00:00:00Z').add(const Duration(days: 1));
  final startIso = _iso(start.year, start.month, start.day);
  final dueSame = dueDay < _daysIn(y, m) ? dueDay : _daysIn(y, m);
  final (ny, nm) = _shift(y, m, 1);
  final due = dueSame > int.parse(closing.substring(8)) ? _iso(y, m, dueSame) : _iso(ny, nm, dueDay < _daysIn(ny, nm) ? dueDay : _daysIn(ny, nm));
  return Cycle(month, startIso, closing, due);
}

/// Meses de resumen ("YYYY-MM-01") de cada cuota de una compra en [count] cuotas.
List<String> installmentMonths(String purchaseDate, int closingDay, int count) {
  final sm = statementMonthOf(purchaseDate, closingDay);
  final y = int.parse(sm.substring(0, 4));
  final m = int.parse(sm.substring(5, 7));
  return List.generate(count, (i) {
    final (sy, smo) = _shift(y, m, i);
    return _iso(sy, smo, 1);
  });
}

String shiftMonth(String month, int delta) {
  final (y, m) = _shift(int.parse(month.substring(0, 4)), int.parse(month.substring(5, 7)), delta);
  return '${y.toString().padLeft(4, '0')}-${_pad(m)}';
}

/// Divide un total en [count] cuotas exactas a centavos: N−1 iguales (truncadas) y la última absorbe la diferencia.
List<String> splitInstallments(String total, int count) {
  final parts = total.split('.');
  final frac = (parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2);
  final cents = BigInt.parse(parts[0]) * BigInt.from(100) + BigInt.parse(frac);
  final each = cents ~/ BigInt.from(count);
  String str(BigInt c) {
    final whole = c ~/ BigInt.from(100);
    final f = (c % BigInt.from(100)).toString().padLeft(2, '0');
    return f == '00' ? '$whole' : (f.endsWith('0') ? '$whole.${f[0]}' : '$whole.$f');
  }

  final out = List.generate(count - 1, (_) => str(each));
  out.add(str(cents - each * BigInt.from(count - 1)));
  return out;
}

class StatementEstimate {
  const StatementEstimate(this.cycle, this.charges, this.installments, this.total, this.paid, this.due);
  final Cycle cycle;
  final String charges;
  final String installments;
  final String total;
  final String paid;
  final String due;
}

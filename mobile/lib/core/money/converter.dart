/// Conversión entre monedas con las cotizaciones disponibles (port de `converter.ts`).
/// Son estimaciones en punto flotante, redondeadas a centavos: los saldos de cada cuenta siguen exactos.
class Quote {
  const Quote({required this.base, required this.quote, required this.rateType, required this.rate, required this.date, required this.manual});
  final String base;
  final String quote;
  final String rateType;
  final double rate;
  final String date;
  final bool manual;
}

class Converter {
  Converter(List<Quote> quotes, {this.usdRateType = 'mep'}) {
    // El balboa circula a la par del dólar por ley.
    final all = [const Quote(base: 'USD', quote: 'PAB', rateType: 'official', rate: 1, date: '1904-01-01', manual: false), ...quotes];
    // Prioridad: manual > público del tipo preferido (USD/ARS) > público más reciente.
    int score(Quote q) {
      final preferred = q.base == 'USD' && q.quote == 'ARS' ? (q.rateType == usdRateType ? 1 : 0) : 1;
      return (q.manual ? 100 : 0) + preferred * 10;
    }

    for (final q in all) {
      if (!(q.rate > 0)) continue;
      final key = '${q.base}/${q.quote}';
      final cur = _pairs[key];
      if (cur == null || score(q) > score(cur) || (score(q) == score(cur) && q.date.compareTo(cur.date) > 0)) _pairs[key] = q;
    }
  }

  final String usdRateType;
  final _pairs = <String, Quote>{};

  double? _direct(String from, String to) {
    final d = _pairs['$from/$to'];
    if (d != null) return d.rate;
    final i = _pairs['$to/$from'];
    return i == null ? null : 1 / i.rate;
  }

  /// Cuánto vale 1 [from] en [to], o `null` si no hay forma de calcularlo.
  double? rate(String from, String to) {
    if (from == to) return 1;
    final d = _direct(from, to);
    if (d != null) return d;
    for (final pivot in const ['USD', 'ARS']) {
      if (pivot == from || pivot == to) continue;
      final a = _direct(from, pivot);
      final b = _direct(pivot, to);
      if (a != null && b != null) return a * b;
    }
    return null;
  }

  /// Convierte un monto decimal y lo devuelve con 2 decimales, o `null` si no hay cotización.
  String? convert(String amount, String from, String to) {
    final r = rate(from, to);
    final n = double.tryParse(amount);
    if (r == null || n == null) return null;
    final s = ((n * r * 100).round() / 100).toStringAsFixed(2);
    return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
  }
}

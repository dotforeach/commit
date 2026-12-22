/// Montos como strings decimales canónicos ("-1234.5"): nunca `double`, para no perder precisión.
/// Misma aritmética que `frontend/src/app/core/money/decimal.ts` (enteros escalados a 4 decimales).
library;

final BigInt _scale = BigInt.from(10000);
final RegExp _canonical = RegExp(r'^-?\d{1,15}(\.\d{1,4})?$');

const String zero = '0';

BigInt _toUnits(String amount) {
  final negative = amount.startsWith('-');
  final parts = amount.replaceFirst('-', '').split('.');
  final int = parts[0].isEmpty ? '0' : parts[0];
  final frac = parts.length > 1 ? parts[1] : '';
  final units = BigInt.parse(int) * _scale + BigInt.parse('${frac}0000'.substring(0, 4));
  return negative ? -units : units;
}

String _fromUnits(BigInt units) {
  final negative = units < BigInt.zero;
  final abs = negative ? -units : units;
  final int = abs ~/ _scale;
  final frac = (abs % _scale).toString().padLeft(4, '0').replaceFirst(RegExp(r'0+$'), '');
  final out = frac.isNotEmpty ? '$int.$frac' : '$int';
  return negative && out != '0' ? '-$out' : out;
}

bool isCanonicalDecimal(String value) => _canonical.hasMatch(value);

String addDecimals(Iterable<String> amounts) => _fromUnits(amounts.fold(BigInt.zero, (sum, a) => sum + _toUnits(a)));
String subDecimals(String a, String b) => _fromUnits(_toUnits(a) - _toUnits(b));
String negateDecimal(String a) => _fromUnits(-_toUnits(a));
int compareDecimals(String a, String b) => _toUnits(a).compareTo(_toUnits(b));
bool isNegative(String a) => _toUnits(a) < BigInt.zero;

/// Proporción a / b, solo para mostrar (barras de progreso).
double ratioOf(String a, String b) {
  final den = _toUnits(b);
  if (den == BigInt.zero) return 0;
  return ((_toUnits(a) * BigInt.from(10000)) ~/ den).toInt() / 10000;
}

/// Interpreta un monto escrito por la persona. Formato de Panamá ("1,234.56"), tolerante:
/// - con punto y coma, el último que aparece es el decimal;
/// - solo puntos: uno solo es decimal; varios son de miles;
/// - solo comas: una sola seguida de exactamente 3 dígitos es de miles; si no, decimal.
String? parseDecimalInput(String input) {
  var s = input.trim().replaceAll(RegExp(r'\s'), '').replaceFirst(RegExp(r'^\+'), '');
  if (s.isEmpty) return null;
  final lastDot = s.lastIndexOf('.');
  final lastComma = s.lastIndexOf(',');
  String? decimalSep;
  if (lastDot >= 0 && lastComma >= 0) {
    decimalSep = lastDot > lastComma ? '.' : ',';
  } else if (lastDot >= 0) {
    decimalSep = s.split('.').length == 2 ? '.' : null;
  } else if (lastComma >= 0) {
    decimalSep = s.split(',').length == 2 && !RegExp(r',\d{3}$').hasMatch(s) ? ',' : null;
  }
  final thousandsSep = decimalSep == '.'
      ? ','
      : decimalSep == ','
          ? '.'
          : lastDot >= 0
              ? '.'
              : ',';
  final parts = decimalSep != null ? s.split(decimalSep) : [s];
  if (parts.length > 2) return null;
  final intPart = _stripThousands(parts[0], thousandsSep);
  if (intPart == null) return null;
  s = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  if (!_canonical.hasMatch(s)) return null;
  return _normalize(s);
}

String? _stripThousands(String int, String sep) {
  if (!int.contains(',') && !int.contains('.')) return int;
  final re = sep == ',' ? RegExp(r'^-?\d{1,3}(,\d{3})+$') : RegExp(r'^-?\d{1,3}(\.\d{3})+$');
  return re.hasMatch(int) ? int.split(sep).join() : null;
}

String _normalize(String s) {
  final negative = s.startsWith('-');
  final parts = s.replaceFirst('-', '').split('.');
  final int = parts[0].replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final frac = (parts.length > 1 ? parts[1] : '').replaceFirst(RegExp(r'0+$'), '');
  final out = frac.isNotEmpty ? '$int.$frac' : int;
  return negative && out != '0' ? '-$out' : out;
}

/// Moneda del catálogo público (`GET /api/currencies`).
class Currency {
  const Currency({required this.code, required this.symbol, required this.decimals});
  factory Currency.fromJson(Map<String, dynamic> j) =>
      Currency(code: j['code'] as String, symbol: j['symbol'] as String, decimals: (j['decimals'] as num).toInt());
  final String code;
  final String symbol;
  final int decimals;
}

/// "$1,234.50" para el dólar; el resto con espacio: "B/. 1,234.50". Coma de miles, punto decimal.
String formatMoney(String amount, Currency currency, {bool roundToInteger = false}) {
  final negative = amount.startsWith('-');
  final parts = amount.replaceFirst('-', '').split('.');
  var intPart = BigInt.parse(parts[0].isEmpty ? '0' : parts[0]);
  var decimals = roundToInteger ? 0 : currency.decimals;
  var frac = parts.length > 1 ? parts[1] : '';
  if (roundToInteger && frac.isNotEmpty && int.parse(frac[0]) >= 5) intPart += BigInt.one;
  final digits = '$frac${'0' * decimals}'.substring(0, decimals);
  final grouped = intPart.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final number = decimals > 0 ? '$grouped.$digits' : grouped;
  final space = currency.symbol == r'$' ? '' : ' ';
  return '${negative ? '-' : ''}${currency.symbol}$space$number';
}

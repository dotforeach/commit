/// Plazos fijos, inversiones y patrimonio (port de `savings-math.ts` y `net-worth.ts`).
/// Los cálculos son estimaciones en punto flotante; los saldos de las cuentas siguen exactos.
library;

import '../core/money/converter.dart';

double _round2(double n) => (n * 100).round() / 100;

class Deposit {
  const Deposit({required this.id, required this.accountId, required this.currency, required this.rateType, required this.startDate, required this.maturityDate, required this.autoRenew, required this.status, required this.revision, required this.institution, required this.principal, required this.annualRate});
  final String id;
  final String accountId;
  final String currency;
  final String rateType;
  final String startDate;
  final String maturityDate;
  final bool autoRenew;
  final String status; // ACTIVE | MATURED | RENEWED | CANCELLED
  final String revision;
  final String institution;
  final String principal;
  final String annualRate; // fracción
}

class DepositDraft {
  const DepositDraft({required this.accountId, required this.currency, required this.rateType, required this.startDate, required this.maturityDate, required this.autoRenew, required this.institution, required this.principal, required this.annualRate});
  final String accountId;
  final String currency;
  final String rateType;
  final String startDate;
  final String maturityDate;
  final bool autoRenew;
  final String institution;
  final String principal;
  final String annualRate;
}

class Asset {
  const Asset({required this.id, required this.assetClass, required this.currency, required this.symbol, required this.name});
  final String id;
  final String assetClass;
  final String currency;
  final String symbol;
  final String name;
}

class ManualPrice {
  const ManualPrice({required this.id, required this.assetId, required this.date, required this.price});
  final String id;
  final String assetId;
  final String date;
  final String price;
}

class Trade {
  const Trade({required this.id, required this.accountId, required this.assetId, required this.type, required this.date, required this.quantity, required this.unitPrice, required this.fees, this.notes});
  final String id;
  final String accountId;
  final String assetId;
  final String type; // BUY | SELL | DIVIDEND | INTEREST | FEE
  final String date;
  final String quantity;
  final String unitPrice;
  final String fees;
  final String? notes;
}

class Investments {
  const Investments(this.assets, this.prices, this.trades);
  final List<Asset> assets;
  final List<ManualPrice> prices;
  final List<Trade> trades;

  ManualPrice? lastPrice(String assetId) {
    final l = prices.where((p) => p.assetId == assetId).toList()..sort((a, b) => b.date.compareTo(a.date) != 0 ? b.date.compareTo(a.date) : b.id.compareTo(a.id));
    return l.firstOrNull;
  }
}

/// Interés simple sobre TNA, base 365 días.
class DepositProjection {
  const DepositProjection(this.days, this.interest, this.total, this.daysLeft, this.matured);
  final int days;
  final double interest;
  final double total;
  final int daysLeft;
  final bool matured;
}

int daysBetween(String from, String to) => DateTime.parse('${to}T00:00:00Z').difference(DateTime.parse('${from}T00:00:00Z')).inDays;

DepositProjection depositProjection(double principal, double annualRate, String start, String maturity, String today) {
  final days = daysBetween(start, maturity);
  final interest = _round2(principal * annualRate * days / 365);
  final left = daysBetween(today, maturity);
  return DepositProjection(days, interest, _round2(principal + interest), left < 0 ? 0 : left, today.compareTo(maturity) >= 0);
}

class Holding {
  Holding(this.assetId);
  final String assetId;
  double quantity = 0;
  double costBasis = 0;
  double avgCost = 0;
  double? lastPrice;
  double? marketValue;
  double? unrealized;
  double realized = 0;
  double income = 0;
}

/// Tenencias por costo promedio ponderado.
List<Holding> computeHoldings(List<Trade> trades, double? Function(String assetId) lastPriceOf) {
  final map = <String, Holding>{};
  final sorted = [...trades]..sort((a, b) => a.date.compareTo(b.date));
  for (final t in sorted) {
    final h = map.putIfAbsent(t.assetId, () => Holding(t.assetId));
    final q = double.tryParse(t.quantity) ?? 0;
    final p = double.tryParse(t.unitPrice) ?? 0;
    final f = double.tryParse(t.fees) ?? 0;
    switch (t.type) {
      case 'BUY':
        h.costBasis += q * p + f;
        h.quantity += q;
      case 'SELL':
        final avg = h.quantity > 0 ? h.costBasis / h.quantity : 0;
        final qty = q < h.quantity ? q : h.quantity;
        h.realized += qty * p - f - avg * qty;
        h.costBasis -= avg * qty;
        h.quantity -= qty;
      case 'DIVIDEND' || 'INTEREST':
        h.income += q * p - f;
      case 'FEE':
        h.realized -= q * p + f;
    }
  }
  for (final h in map.values) {
    h.quantity = (h.quantity * 1e10).round() / 1e10;
    h.lastPrice = lastPriceOf(h.assetId);
    h.marketValue = h.lastPrice == null ? null : _round2(h.quantity * h.lastPrice!);
    h.avgCost = h.quantity > 0 ? h.costBasis / h.quantity : 0;
    h.unrealized = h.marketValue == null ? null : _round2(h.marketValue! - h.costBasis);
    h.costBasis = _round2(h.costBasis);
    h.realized = _round2(h.realized);
    h.income = _round2(h.income);
  }
  return map.values.toList();
}

/// Monto en efectivo que mueve una operación (siempre positivo).
double cashAmount(String type, double quantity, double unitPrice, double fees) {
  final gross = quantity * unitPrice;
  return _round2(type == 'BUY' || type == 'FEE' ? gross + fees : gross - fees);
}

class NetWorthItem {
  const NetWorthItem(this.kind, this.label, this.currency, this.amount);
  final String kind; // account | deposit | investment | debt
  final String label;
  final String currency;
  final double amount; // positivo = activo, negativo = pasivo
}

class NetWorth {
  const NetWorth(this.currency, this.assets, this.liabilities, this.total, this.byKind, this.missing);
  final String currency;
  final double assets;
  final double liabilities;
  final double total;
  final Map<String, double> byKind;
  final List<String> missing;
}

NetWorth computeNetWorth(List<NetWorthItem> items, String base, Converter converter) {
  final byKind = {'account': 0.0, 'deposit': 0.0, 'investment': 0.0, 'debt': 0.0};
  final missing = <String>[];
  var assets = 0.0, liabilities = 0.0;
  for (final i in items) {
    if (i.amount == 0) continue;
    final rate = converter.rate(i.currency, base);
    if (rate == null) {
      missing.add('${i.label} (${i.currency})');
      continue;
    }
    final v = i.amount * rate;
    byKind[i.kind] = byKind[i.kind]! + v;
    if (v >= 0) {
      assets += v;
    } else {
      liabilities += -v;
    }
  }
  return NetWorth(base, _round2(assets), _round2(liabilities), _round2(assets - liabilities), {for (final e in byKind.entries) e.key: _round2(e.value)}, missing);
}

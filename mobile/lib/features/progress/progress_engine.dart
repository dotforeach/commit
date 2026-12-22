/// "De 0 a 100": puntaje de salud financiera, ruta de niveles y consejos (port de
/// `frontend/.../progress-engine.ts`). Todo en la moneda principal del hogar.
library;

class FinanceSnapshot {
  const FinanceSnapshot({
    required this.avgIncome,
    required this.avgExpenses,
    required this.emergencySaved,
    required this.hasEmergencyGoal,
    required this.monthlyDebtPayments,
    required this.highRateDebts,
    required this.budgetItems,
    required this.budgetOver,
    required this.monthsRecorded,
    required this.accounts,
    required this.transactions,
    required this.hasIncomeSource,
    required this.liquidCash,
    this.investedValue = 0,
    this.investmentClasses = 0,
  });
  final double avgIncome;
  final double avgExpenses;
  final double emergencySaved;
  final bool hasEmergencyGoal;
  final double monthlyDebtPayments;
  final int highRateDebts;

  /// Ítems del presupuesto del mes y cuántos se pasaron (`null` = no hay presupuesto).
  final int? budgetItems;
  final int budgetOver;
  final int monthsRecorded;
  final int accounts;
  final int transactions;
  final bool hasIncomeSource;
  final double liquidCash;

  /// Lo invertido (inversiones + plazos fijos) y cuántas clases distintas (plazo fijo cuenta como una).
  final double investedValue;
  final int investmentClasses;

  bool get hasBudget => budgetItems != null && budgetItems! > 0;
  double get savingsRate => avgIncome > 0 ? (avgIncome - avgExpenses) / avgIncome : 0;
  double get emergencyMonths => avgExpenses > 0 ? emergencySaved / avgExpenses : (emergencySaved > 0 ? 6 : 0);
}

class ScoreComponent {
  const ScoreComponent(this.key, this.points, this.max, this.value);
  final String key;
  final double points;
  final double max;
  final double? value;
}

class HealthScore {
  const HealthScore(this.score, this.components);
  final int score;
  final List<ScoreComponent> components;
}

double _clamp01(double x) => x.clamp(0.0, 1.0);
double _pts(double ratio, double max) => (_clamp01(ratio) * max * 10).round() / 10;

HealthScore healthScore(FinanceSnapshot s) {
  final rate = s.savingsRate;
  final debtRatio = s.avgIncome > 0 ? s.monthlyDebtPayments / s.avgIncome : (s.monthlyDebtPayments > 0 ? 1.0 : 0.0);
  final adherence = s.hasBudget ? (s.budgetItems! - s.budgetOver) / s.budgetItems! : null;
  final components = [
    // Ahorrar el 20% del ingreso = puntaje completo.
    ScoreComponent('savings', s.avgIncome > 0 ? _pts(rate / 0.2, 25) : 0, 25, s.avgIncome > 0 ? rate : null),
    // 6 meses de gastos cubiertos = completo.
    ScoreComponent('emergency', _pts(s.emergencyMonths / 6, 25), 25, s.emergencyMonths),
    // Cuotas ≤ 10% del ingreso = completo; ≥ 50% = cero.
    ScoreComponent('debt', _pts((0.5 - debtRatio) / 0.4, 25), 25, debtRatio),
    ScoreComponent('budget', adherence == null ? 0 : _pts(adherence, 15), 15, adherence),
    ScoreComponent('consistency', _pts(s.monthsRecorded / 3, 10), 10, s.monthsRecorded.toDouble()),
  ];
  return HealthScore(components.fold<double>(0, (a, c) => a + c.points).round(), components);
}

class Check {
  const Check(this.label, this.done);
  final String label;
  final bool done;
}

class Level {
  const Level(this.name, this.goal, this.checks);
  final String name;
  final String goal;
  final List<Check> checks;
  bool get done => checks.every((c) => c.done);
}

/// Los 7 niveles y el índice del primero sin completar (7 = todos).
({List<Level> levels, int current}) levels(FinanceSnapshot s) {
  final m = s.emergencyMonths;
  final all = [
    Level('Empezar', 'Registrar tus cuentas, tus ingresos y tus gastos.', [Check('Tener una cuenta', s.accounts > 0), Check('Registrar un ingreso', s.hasIncomeSource), Check('Al menos 5 movimientos', s.transactions >= 5)]),
    Level('Controlar', 'Tener un presupuesto y registrar un mes completo.', [Check('Presupuesto del mes', s.hasBudget), Check('Un mes completo registrado', s.monthsRecorded >= 1)]),
    Level('Colchón', 'Un fondo de emergencia de al menos 1 mes de gastos.', [Check('Meta de fondo de emergencia', s.hasEmergencyGoal), Check('1 mes de gastos ahorrado', m >= 1)]),
    Level('Sin deudas caras', 'Salir de las deudas de tasa alta.', [Check('Ninguna deuda con tasa alta', s.highRateDebts == 0)]),
    Level('Fondo completo', 'Llegar a 3 meses de gastos en tu fondo.', [Check('3 meses de gastos ahorrados', m >= 3)]),
    Level('Ahorrar', 'Ahorrar el 20% de tus ingresos.', [Check('Ahorro del 20% o más', s.avgIncome > 0 && s.savingsRate >= 0.2)]),
    Level('Invertir', 'Poner a trabajar tu dinero en inversiones.', [Check('Tener inversiones', s.investedValue > 0), Check('Dos o más tipos de inversión', s.investmentClasses >= 2)]),
  ];
  final current = all.indexWhere((l) => !l.done);
  return (levels: all, current: current == -1 ? all.length : current);
}

class Tip {
  const Tip(this.key, this.title, this.body, this.route, this.priority);
  final String key;
  final String title;
  final String body;
  final String route;
  final int priority;
}

List<Tip> tips(FinanceSnapshot s) {
  final m = s.emergencyMonths;
  final rate = s.savingsRate;
  final list = <(bool, Tip)>[
    (s.highRateDebts > 0, const Tip('debt.avalanche', 'Tienes deudas caras', 'Las tasas altas (tarjeta financiada, préstamos personales) te comen el sueldo. Pon todo el extra en la de mayor tasa: método avalancha.', '/deudas', 90)),
    (!s.hasEmergencyGoal, const Tip('emergency.start', 'Arma tu fondo de emergencia', 'Es lo primero que te protege de un imprevisto sin endeudarte. Empieza por un mes de gastos.', '/ahorro', 80)),
    (!s.hasBudget, const Tip('budget.create', 'Arma el presupuesto del mes', 'Decidir antes cuánto gastar en cada cosa es la forma más simple de que alcance.', '/presupuesto', 75)),
    (s.budgetOver > 0, const Tip('budget.over', 'Te pasaste en alguna categoría', 'Revisa en qué y ajusta el resto del mes, o corrige el límite si no era realista.', '/presupuesto', 70)),
    (s.avgIncome > 0 && rate < 0.1, const Tip('savings.low', 'Estás ahorrando menos del 10%', 'Revisa suscripciones, delivery y gastos hormiga: suelen ser lo más fácil de recortar.', '/movimientos', 60)),
    (s.hasEmergencyGoal && m < 3, const Tip('emergency.grow', 'Sigue con el fondo de emergencia', 'La meta recomendada son 3 a 6 meses de gastos. Automatiza un aporte el día que cobras.', '/ahorro', 50)),
    (s.avgExpenses > 0 && s.liquidCash > 2 * s.avgExpenses && m >= 1, const Tip('cash.idle', 'Tienes dinero quieto', 'Con la inflación, la plata parada pierde valor. Con el colchón cubierto, mira plazos fijos o fondos de inversión de liquidez.', '/ahorro', 40)),
    (s.investedValue > 0 && s.investmentClasses < 2, const Tip('invest.diversify', 'Diversifica', 'Tienes todo en un solo tipo de inversión. Repartir entre clases (plazo fijo, fondos, acciones, bonos) baja el riesgo.', '/inversiones', 30)),
    (s.transactions > 0 && s.monthsRecorded < 3, const Tip('record.consistency', 'Registra todos los meses', 'Con 3 meses seguidos de movimientos, tus promedios y tu puntaje se vuelven confiables.', '/movimientos', 20)),
  ];
  return [for (final (applies, t) in list) if (applies) t]..sort((a, b) => b.priority.compareTo(a.priority));
}

/// Los 3 meses completos anteriores a [today] ("YYYY-MM").
List<String> lastFullMonths(String today, [int n = 3]) {
  final y = int.parse(today.substring(0, 4));
  final m = int.parse(today.substring(5, 7));
  return List.generate(n, (i) {
    final t = y * 12 + (m - 1) - (i + 1);
    return '${t ~/ 12}-${(t % 12 + 1).toString().padLeft(2, '0')}';
  });
}

/// Pago mensual de un préstamo francés (cuota fija).
double frenchPayment(double principal, double annualRate, int months) {
  if (months <= 0) return 0;
  if (annualRate == 0) return principal / months;
  final r = annualRate / 12;
  final f = _pow(1 + r, months);
  return principal * r * f / (f - 1);
}

double _pow(double b, int e) {
  var out = 1.0;
  for (var i = 0; i < e; i++) {
    out *= b;
  }
  return out;
}

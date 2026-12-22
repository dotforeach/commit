/// Calculadoras financieras (puerto de `features/tools/tools-math.ts`, `tax-math.ts` y `bank-rates.ts`).
/// Proyecciones en punto flotante redondeadas a centavos: son estimaciones educativas, no ofertas de un banco.
library;

import 'dart:math' as math;

/// Math.round de JavaScript (los .5 suben).
double _round2(double n) => (n * 100 + 0.5).floorToDouble() / 100;
double _round2Eps(double n) => ((n + 2.220446049250313e-16) * 100 + 0.5).floorToDouble() / 100;

// ── Interés compuesto ──
class CompoundYear {
  const CompoundYear(this.year, this.contributed, this.interest, this.balance);
  final int year;
  final double contributed, interest, balance;
}

class CompoundResult {
  const CompoundResult(this.rows, this.finalRow, this.effectiveRate);
  final List<CompoundYear> rows;
  final CompoundYear finalRow;
  final double effectiveRate;
}

CompoundResult compoundGrowth({required double initial, required double monthly, required double annualRate, required double years}) {
  final r = annualRate / 12;
  var balance = initial;
  var contributed = initial;
  final rows = <CompoundYear>[];
  final total = (years * 12 + 0.5).floor();
  for (var m = 1; m <= total; m++) {
    balance = balance * (1 + r) + monthly; // aporte al final de cada mes
    contributed += monthly;
    if (m % 12 == 0 || m == total) rows.add(CompoundYear((m / 12).ceil(), _round2(contributed), _round2(balance - contributed), _round2(balance)));
  }
  final last = rows.isEmpty ? CompoundYear(0, _round2(initial), 0, _round2(initial)) : rows.last;
  return CompoundResult(rows, last, math.pow(1 + r, 12).toDouble() - 1);
}

// ── Hipoteca (sistema francés) ──
double payment(double principal, double annualRate, int months) {
  if (months <= 0) return 0;
  final r = annualRate / 12;
  return r == 0 ? principal / months : (principal * r) / (1 - math.pow(1 + r, -months));
}

class MortgageYear {
  const MortgageYear(this.year, this.interest, this.principal, this.balance);
  final int year;
  final double interest, principal, balance;
}

class MortgageResult {
  const MortgageResult({required this.loan, required this.firstPayment, required this.laterPayment, required this.totalInterest, required this.totalPaid, required this.yearly});
  final double loan, firstPayment, totalInterest, totalPaid;
  final double? laterPayment;
  final List<MortgageYear> yearly;
}

MortgageResult mortgage({required double price, required double downPayment, required double annualRate, required double years, double subsidyPoints = 0, double subsidyYears = 0}) {
  final loan = math.max(price - downPayment, 0.0);
  final months = (years * 12 + 0.5).floor();
  final subsidyMonths = subsidyPoints > 0 ? math.min((subsidyYears * 12 + 0.5).floor(), months) : 0;
  final subsidized = math.max(annualRate - subsidyPoints, 0.0);
  var balance = loan;
  var current = payment(loan, subsidyMonths > 0 ? subsidized : annualRate, months);
  final firstPayment = current;
  double? later;
  var totalInterest = 0.0, totalPaid = 0.0, yi = 0.0, yp = 0.0;
  final yearly = <MortgageYear>[];
  for (var m = 1; m <= months && balance > 0.005; m++) {
    if (m == subsidyMonths + 1 && subsidyMonths > 0) {
      current = payment(balance, annualRate, months - subsidyMonths);
      later = current;
    }
    final rate = m <= subsidyMonths ? subsidized : annualRate;
    final interest = balance * (rate / 12);
    final principal = math.min(current - interest, balance);
    balance -= principal;
    totalInterest += interest;
    totalPaid += interest + principal;
    yi += interest;
    yp += principal;
    if (m % 12 == 0 || m == months) {
      yearly.add(MortgageYear((m / 12).ceil(), _round2(yi), _round2(yp), _round2(math.max(balance, 0.0))));
      yi = 0;
      yp = 0;
    }
  }
  return MortgageResult(loan: _round2(loan), firstPayment: _round2(firstPayment), laterPayment: later == null ? null : _round2(later), totalInterest: _round2(totalInterest), totalPaid: _round2(totalPaid), yearly: yearly);
}

// ── Tarjeta de crédito ──
class CardPayoff {
  const CardPayoff(this.months, this.totalInterest, this.totalPaid, this.never);
  final int months;
  final double totalInterest, totalPaid;
  final bool never;
}

CardPayoff cardPayoff({required double balance, required double annualRate, required double? fixedPayment, required double minimumPct, required double minimumFloor, int maxMonths = 600}) {
  final r = annualRate / 12;
  var bal = balance;
  var months = 0;
  var totalInterest = 0.0, totalPaid = 0.0;
  while (bal > 0.005 && months < maxMonths) {
    months++;
    final interest = bal * r;
    bal += interest;
    totalInterest += interest;
    final due = fixedPayment ?? math.max(bal * minimumPct, minimumFloor);
    final pay = math.min(due, bal);
    if (pay <= interest + 0.0001 && months > 1) return CardPayoff(months, _round2(totalInterest), _round2(totalPaid), true);
    bal -= pay;
    totalPaid += pay;
  }
  return CardPayoff(months, _round2(totalInterest), _round2(totalPaid), bal > 0.005);
}

// ── Tarjeta de débito ──
class DebitCost {
  const DebitCost(this.fees, this.interestEarned, this.net);
  final double fees, interestEarned, net;
}

DebitCost debitAnnualCost({required double annualFees, required double otherAtmPerMonth, required double otherAtmFee, required double extraTellerPerMonth, required double tellerFee, required double annualRate, required double averageBalance}) {
  final fees = annualFees + 12 * (otherAtmPerMonth * otherAtmFee + extraTellerPerMonth * tellerFee);
  final interestEarned = averageBalance * annualRate;
  return DebitCost(_round2(fees), _round2(interestEarned), _round2(fees - interestEarned));
}

// ── Débito vs. crédito ──
class PurchaseOption {
  const PurchaseOption(this.key, this.netCost, this.interest, this.cashback);
  final String key; // debit | creditFull | creditFinanced
  final double netCost, interest, cashback;
}

List<PurchaseOption> debitVsCredit({required double amount, required double cashbackPct, required double annualRate, required int months}) {
  final cashback = _round2(amount * cashbackPct);
  final financedMonths = math.max(months, 2);
  final monthlyPay = payment(amount, annualRate, financedMonths);
  final interest = _round2(monthlyPay * financedMonths - amount);
  return [
    const PurchaseOption('debit', 0, 0, 0),
    PurchaseOption('creditFull', -cashback, 0, cashback),
    PurchaseOption('creditFinanced', _round2(interest - cashback), interest, cashback),
  ];
}

// ── Impuestos de Panamá (asalariados) ──
const panamaSocialSecurity = 0.0975;
const panamaEducationInsurance = 0.0125;
const panamaPaymentsPerYear = 13;
const maxTaxRows = 200;

/// ISR anual según la tabla progresiva: 0 % hasta 11,000; 15 % del excedente hasta 50,000; 5,850 + 25 % del excedente.
double annualIncomeTax(double annualIncome) {
  if (annualIncome > 50000) return _round2Eps(5850 + (annualIncome - 50000) * 0.25);
  if (annualIncome > 11000) return _round2Eps((annualIncome - 11000) * 0.15);
  return 0;
}

class SalaryBreakdown {
  const SalaryBreakdown({required this.gross, required this.socialSecurity, required this.educationInsurance, required this.incomeTax, required this.totalDeductions, required this.net});
  final double gross, socialSecurity, educationInsurance, incomeTax, totalDeductions, net;
}

SalaryBreakdown salaryBreakdown(double monthlyGross, {double socialSecurity = panamaSocialSecurity, double educationInsurance = panamaEducationInsurance}) {
  final gross = math.max(monthlyGross, 0.0);
  final ss = _round2Eps(gross * socialSecurity);
  final se = _round2Eps(gross * educationInsurance);
  final isr = _round2Eps(annualIncomeTax(gross * panamaPaymentsPerYear) / panamaPaymentsPerYear);
  final total = _round2Eps(ss + se + isr);
  return SalaryBreakdown(gross: gross, socialSecurity: ss, educationInsurance: se, incomeTax: isr, totalDeductions: total, net: _round2Eps(gross - total));
}

SalaryBreakdown toBiweekly(SalaryBreakdown b) {
  double half(double n) => _round2Eps(n / 2);
  return SalaryBreakdown(gross: half(b.gross), socialSecurity: half(b.socialSecurity), educationInsurance: half(b.educationInsurance), incomeTax: half(b.incomeTax), totalDeductions: half(b.totalDeductions), net: half(b.net));
}

({List<SalaryBreakdown> rows, bool truncated}) salaryTable(double from, double to, double step, {double socialSecurity = panamaSocialSecurity, double educationInsurance = panamaEducationInsurance}) {
  if (!(step > 0) || !(from >= 0) || !(to >= from)) return (rows: const [], truncated: false);
  final rows = <SalaryBreakdown>[];
  var s = from;
  for (; s <= to + 1e-9 && rows.length < maxTaxRows; s = _round2Eps(s + step)) {
    rows.add(salaryBreakdown(s, socialSecurity: socialSecurity, educationInsurance: educationInsurance));
  }
  return (rows: rows, truncated: s <= to + 1e-9);
}

// ── Tasas de referencia (revisadas el 2026-11-27) ──
const ratesCheckedAt = '2026-11-27';

class BankRate {
  const BankRate(this.bank, this.product, this.rate, this.source, {this.annualFee});
  final String bank, product, source;
  final double rate;
  final double? annualFee;
}

const _sbp = 'Superintendencia de Bancos, tarifario de tasas nominales (julio 2026), vía Nexo';
const _acodeco = 'Acodeco, estudio de tarjetas de crédito (mayo 2026), vía La Estrella de Panamá';

const mortgageRates = [
  BankRate('Banistmo', 'Hipoteca (no preferencial)', 0.062, _sbp),
  BankRate('Banco General', 'Hipoteca (no preferencial)', 0.07, _sbp),
  BankRate('Caja de Ahorros', 'Hipoteca (no preferencial)', 0.0725, _sbp),
  BankRate('Banco Nacional de Panamá', 'Hipoteca (no preferencial)', 0.08, _sbp),
];
const mortgageSystemAverage = 0.0623;

const cardRates = [
  BankRate('Banco de Occidente', 'Platino', 0.12, _acodeco),
  BankRate('Banistmo', 'Oro / Gold', 0.165, _acodeco, annualFee: 0),
  BankRate('Banco Nacional de Panamá', 'Varios productos', 0.18, _acodeco),
  BankRate('Mercantil Bank', 'Varios productos', 0.18, _acodeco),
  BankRate('Banco General', 'Cash Back Clásica / Esencial', 0.1899, _acodeco, annualFee: 0),
  BankRate('Global Bank', 'Cash Back Clásica / Esencial', 0.1899, _acodeco, annualFee: 50),
];

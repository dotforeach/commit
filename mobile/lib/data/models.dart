import '../core/money/decimal.dart';
import '../core/recurrence.dart';

/// Modelos descifrados (los payloads de la API vienen cifrados; ver HouseholdRepository).

enum AccountType { cash, checking, savings, digitalWallet, creditCard, investment, loan, other }

AccountType accountTypeFrom(String s) => switch (s) {
      'CASH' => AccountType.cash,
      'CHECKING' => AccountType.checking,
      'SAVINGS' => AccountType.savings,
      'DIGITAL_WALLET' => AccountType.digitalWallet,
      'CREDIT_CARD' => AccountType.creditCard,
      'INVESTMENT' => AccountType.investment,
      'LOAN' => AccountType.loan,
      _ => AccountType.other,
    };

class CardInfo {
  const CardInfo({required this.closingDay, required this.dueDay, this.network, this.lastFour, this.creditLimit});
  final int closingDay;
  final int dueDay;
  final String? network;
  final String? lastFour;
  final String? creditLimit;
}

class Account {
  const Account({
    required this.id,
    required this.type,
    required this.currency,
    required this.name,
    required this.initialBalance,
    required this.archived,
    required this.includeInNetWorth,
    this.institution,
    this.color,
    this.revision = '0',
    this.card,
  });
  final String revision;

  /// Solo tarjetas de crédito.
  final CardInfo? card;
  final String id;
  final AccountType type;
  final String currency;
  final String name;
  final String initialBalance;
  final String? institution;
  final String? color;
  final bool archived;
  final bool includeInNetWorth;

  /// Tarjetas y préstamos representan deuda: el saldo se muestra como "lo que debes".
  bool get isLiability => type == AccountType.creditCard || type == AccountType.loan;
}

class Category {
  const Category({required this.id, required this.kind, required this.name, required this.archived, this.icon, this.color, this.parentId, this.budgetGroup, this.systemKey});
  final String id;
  final String kind; // INCOME | EXPENSE
  final String name;
  final String? icon;
  final String? color;
  final String? parentId;
  final String? budgetGroup;
  final String? systemKey;
  final bool archived;
  bool get isIncome => kind == 'INCOME';
}

enum TxType { income, expense, transferOut, transferIn, adjustmentIn, adjustmentOut }

TxType txTypeFrom(String s) => switch (s) {
      'INCOME' => TxType.income,
      'EXPENSE' => TxType.expense,
      'TRANSFER_OUT' => TxType.transferOut,
      'TRANSFER_IN' => TxType.transferIn,
      'ADJUSTMENT_IN' => TxType.adjustmentIn,
      _ => TxType.adjustmentOut,
    };

String txTypeToApi(TxType t) => switch (t) {
      TxType.income => 'INCOME',
      TxType.expense => 'EXPENSE',
      TxType.transferOut => 'TRANSFER_OUT',
      TxType.transferIn => 'TRANSFER_IN',
      TxType.adjustmentIn => 'ADJUSTMENT_IN',
      TxType.adjustmentOut => 'ADJUSTMENT_OUT',
    };

class Transaction {
  const Transaction({
    required this.id,
    required this.accountId,
    required this.categoryId,
    required this.type,
    required this.date,
    required this.amount,
    required this.description,
    required this.revision,
    this.notes,
    this.transferGroupId,
    this.debtId,
    this.installmentPlanId,
    this.loanDebtId,
  });
  final String? installmentPlanId;
  /// Dinero recibido por una deuda: suma a lo disponible, pero no es un ingreso.
  final String? loanDebtId;
  final String id;
  final String accountId;
  final String? categoryId;
  final TxType type;
  final String date; // YYYY-MM-DD
  final String amount; // siempre positivo; el signo lo da el tipo
  final String description;
  final String? notes;
  final String? transferGroupId;
  final String? debtId;
  final String revision;

  bool get isInflow => type == TxType.income || type == TxType.transferIn || type == TxType.adjustmentIn;

  /// Con signo desde el punto de vista de la cuenta (+ entra, − sale).
  String get signedAmount => isInflow ? amount : negateDecimal(amount);
}

/// Lo que se muestra en la lista: un movimiento, o una transferencia con sus dos patas.
class LedgerEntry {
  const LedgerEntry.single(Transaction this.tx)
      : out = null,
        inn = null;
  const LedgerEntry.transfer(Transaction this.out, Transaction this.inn) : tx = null;
  final Transaction? tx;
  final Transaction? out;
  final Transaction? inn;
  bool get isTransfer => tx == null;
  String get date => tx?.date ?? out!.date;
  String get id => tx?.id ?? out!.id;
}

class BudgetItem {
  const BudgetItem({required this.id, required this.categoryId, required this.amount, required this.alertThreshold, required this.rollover});
  final String id;
  final String categoryId;
  final String amount;
  final int alertThreshold;
  final bool rollover;
}

class Budget {
  const Budget({required this.id, required this.year, required this.month, required this.method, required this.currency, required this.expectedIncome, required this.items, this.revision = '0'});
  final String revision;
  final String id;
  final int year;
  final int month;
  final String method;
  final String currency;
  final String? expectedIncome;
  final List<BudgetItem> items;
}

class DebtPayment {
  const DebtPayment({required this.id, required this.date, required this.amount, this.principalPart, this.interestPart});
  final String id;
  final String date;
  final String amount;
  final String? principalPart;
  final String? interestPart;
}

class Debt {
  const Debt({
    required this.id,
    required this.name,
    required this.kind,
    required this.currency,
    required this.status,
    required this.originalAmount,
    required this.payments,
    this.lender,
    this.annualRate,
    this.minimumPayment,
    this.paymentDay,
    this.termMonths,
    this.revision = '0',
    this.accountId,
    this.rateType = 'FIXED',
    this.amortization = 'FRENCH',
    this.startDate = '',
    this.indexName,
    this.critical,
  });
  final String revision;
  final String? accountId;
  final String rateType;
  final String amortization;
  final String startDate;
  final String? indexName;
  final bool? critical;
  final String id;
  final String name;
  final String kind;
  final String currency;
  final String status;
  final String originalAmount;
  final String? lender;
  final String? annualRate; // fracción: "0.6" = 60 %
  final String? minimumPayment;
  final int? paymentDay;
  final int? termMonths;
  final List<DebtPayment> payments;

  /// Saldo exacto = monto original − capital pagado.
  String get balance => subDecimals(originalAmount, addDecimals([for (final p in payments) p.principalPart ?? p.amount]));
  bool get isActive => status == 'ACTIVE';
}

class Contribution {
  const Contribution({required this.id, required this.date, required this.amount});
  final String id;
  final String date;
  final String amount;
}

class Goal {
  const Goal({required this.id, required this.name, required this.kind, required this.currency, required this.status, required this.targetAmount, required this.contributions, this.targetDate, this.revision = '0', this.accountId, this.priority = 50, this.monthsOfExpenses});
  final String revision;
  final String? accountId;
  final int priority;
  final int? monthsOfExpenses;
  final String id;
  final String name;
  final String kind;
  final String currency;
  final String status;
  final String targetAmount;
  final String? targetDate;
  final List<Contribution> contributions;
  String get saved => addDecimals([for (final c in contributions) c.amount]);
}

/// Saldo actual de cada cuenta = saldo inicial + entradas − salidas (en deudas: inicial − (entradas − salidas)).
Map<String, String> computeBalances(List<Account> accounts, List<Transaction> txs) {
  final flows = <String, List<String>>{};
  for (final t in txs) {
    (flows[t.accountId] ??= []).add(t.signedAmount);
  }
  return {
    for (final a in accounts)
      a.id: () {
        final net = addDecimals(flows[a.id] ?? const ['0']);
        return a.isLiability ? subDecimals(a.initialBalance, net) : addDecimals([a.initialBalance, net]);
      }(),
  };
}

/// Agrupa las patas de cada transferencia y ordena por fecha (más reciente primero).
List<LedgerEntry> buildLedger(List<Transaction> txs) {
  final entries = <LedgerEntry>[];
  final legs = <String, List<Transaction>>{};
  for (final t in txs) {
    if (t.transferGroupId == null) {
      entries.add(LedgerEntry.single(t));
    } else {
      (legs[t.transferGroupId!] ??= []).add(t);
    }
  }
  for (final group in legs.values) {
    final out = group.where((t) => t.type == TxType.transferOut).firstOrNull;
    final inn = group.where((t) => t.type == TxType.transferIn).firstOrNull;
    if (out != null && inn != null) entries.add(LedgerEntry.transfer(out, inn));
  }
  entries.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.id.compareTo(a.id);
  });
  return entries;
}

String accountTypeToApi(AccountType t) => switch (t) {
      AccountType.cash => 'CASH',
      AccountType.checking => 'CHECKING',
      AccountType.savings => 'SAVINGS',
      AccountType.digitalWallet => 'DIGITAL_WALLET',
      AccountType.creditCard => 'CREDIT_CARD',
      AccountType.investment => 'INVESTMENT',
      AccountType.loan => 'LOAN',
      AccountType.other => 'OTHER',
    };

/// Datos de un formulario de cuenta (sin id ni revisión).
class AccountDraft {
  const AccountDraft({required this.name, required this.type, required this.currency, required this.initialBalance, this.institution, this.color, this.includeInNetWorth = true, this.card});
  final String? color;
  final String name;
  final AccountType type;
  final String currency;
  final String initialBalance;
  final String? institution;
  final bool includeInNetWorth;
  final CardInfo? card;
}

class BudgetDraftItem {
  const BudgetDraftItem({required this.categoryId, required this.amount, this.rollover = false, this.alertThreshold = 80});
  final String categoryId;
  final String amount;
  final bool rollover;
  final int alertThreshold;
}

class BudgetDraft {
  const BudgetDraft({required this.method, required this.currency, required this.expectedIncome, required this.items});
  final String method;
  final String currency;
  final String? expectedIncome;
  final List<BudgetDraftItem> items;
}

class DebtDraft {
  const DebtDraft({
    required this.name,
    required this.kind,
    required this.currency,
    required this.originalAmount,
    required this.startDate,
    this.lender,
    this.annualRate,
    this.minimumPayment,
    this.termMonths,
    this.paymentDay,
    this.status = 'ACTIVE',
    this.accountId,
    this.rateType = 'FIXED',
    this.amortization = 'FRENCH',
    this.indexName,
    this.critical,
  });
  final String name;
  final String kind;
  final String currency;
  final String originalAmount;
  final String startDate;
  final String? lender;
  final String? annualRate;
  final String? minimumPayment;
  final int? termMonths;
  final int? paymentDay;
  final String status;
  final String? accountId;
  final String rateType;
  final String amortization;
  final String? indexName;
  final bool? critical;

  factory DebtDraft.fromDebt(Debt d, {String? status}) => DebtDraft(
        name: d.name,
        kind: d.kind,
        currency: d.currency,
        originalAmount: d.originalAmount,
        startDate: d.startDate,
        lender: d.lender,
        annualRate: d.annualRate,
        minimumPayment: d.minimumPayment,
        termMonths: d.termMonths,
        paymentDay: d.paymentDay,
        status: status ?? d.status,
        accountId: d.accountId,
        rateType: d.rateType,
        amortization: d.amortization,
        indexName: d.indexName,
        critical: d.critical,
      );
}

class GoalDraft {
  const GoalDraft({required this.name, required this.kind, required this.currency, required this.targetAmount, this.targetDate, this.status = 'ACTIVE', this.priority = 50, this.accountId, this.monthsOfExpenses});
  final String name;
  final String kind;
  final String currency;
  final String targetAmount;
  final String? targetDate;
  final String status;
  final int priority;
  final String? accountId;
  final int? monthsOfExpenses;
}


/// Regla de movimiento recurrente (ingreso o gasto que se repite).
class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.accountId,
    required this.categoryId,
    required this.type,
    required this.frequency,
    required this.interval,
    required this.dayOfMonth,
    required this.startDate,
    required this.endDate,
    required this.nextRunOn,
    required this.autoPost,
    required this.isSalary,
    required this.active,
    required this.amount,
    required this.description,
    required this.revision,
  });
  final String id;
  final String accountId;
  final String? categoryId;
  final String type; // INCOME | EXPENSE
  final String frequency;
  final int interval;
  final int? dayOfMonth;
  final String startDate;
  final String? endDate;
  final String nextRunOn;
  final bool autoPost;
  final bool isSalary;
  final bool active;
  final String amount;
  final String description;
  final String revision;

  Schedule get schedule => Schedule(frequency: frequency, interval: interval, dayOfMonth: dayOfMonth, startDate: startDate, endDate: endDate);
}

class RuleDraft {
  const RuleDraft({
    required this.accountId,
    required this.categoryId,
    required this.type,
    required this.frequency,
    required this.interval,
    required this.dayOfMonth,
    required this.startDate,
    required this.endDate,
    required this.autoPost,
    required this.isSalary,
    required this.active,
    required this.amount,
    required this.description,
  });
  final String accountId;
  final String? categoryId;
  final String type;
  final String frequency;
  final int interval;
  final int? dayOfMonth;
  final String startDate;
  final String? endDate;
  final bool autoPost;
  final bool isSalary;
  final bool active;
  final String amount;
  final String description;

  Schedule get schedule => Schedule(frequency: frequency, interval: interval, dayOfMonth: dayOfMonth, startDate: startDate, endDate: endDate);
}


class Installment {
  const Installment({required this.id, required this.number, required this.dueMonth, required this.amount});
  final String id;
  final int number;
  final String dueMonth; // YYYY-MM-01
  final String amount;
}

/// Compra en cuotas con tarjeta.
class InstallmentPlan {
  const InstallmentPlan({required this.id, required this.creditCardId, required this.transactionId, required this.installmentsCount, required this.totalAmount, required this.installmentAmount, required this.installments});
  final String id;
  final String creditCardId;
  final String transactionId;
  final int installmentsCount;
  final String totalAmount;
  final String installmentAmount;
  final List<Installment> installments;
}

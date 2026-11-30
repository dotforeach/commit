/**
 * Tablas del hogar que entran en el respaldo, en ORDEN DE DEPENDENCIAS (al restaurar, cada una
 * solo apunta a tablas anteriores o a sí misma). Todas tienen `payload` + `keyVersion` cifrados
 * en el navegador con la clave del hogar; el servidor nunca los abre.
 *
 * - `id`: columna que identifica la fila (y que el navegador usa como dato asociado al cifrar).
 * - `cols`: columnas en claro permitidas (todo lo demás se ignora).
 * - `refs`: columnas que apuntan a otra tabla del MISMO hogar (se verifica al restaurar).
 * - `users`: columnas que apuntan a una persona: si no es miembro activo del hogar destino, se
 *   reemplaza por quien restaura (`self`) o se deja vacía (`null`).
 */
export type ColType = 'uuid' | 'uuid?' | 'str' | 'str?' | 'int' | 'int?' | 'bool' | 'date' | 'date?';

export interface BackupTable {
  delegate: string;
  id: string;
  cols: Record<string, ColType>;
  refs?: Record<string, { table: string; allowGlobal?: boolean }>;
  users?: Record<string, 'self' | 'null'>;
  /** Filas que se referencian entre sí dentro de la misma tabla (p. ej. subcategorías). */
  selfRef?: string;
}

export const BACKUP_TABLES: Record<string, BackupTable> = {
  accounts: {
    delegate: 'account',
    id: 'id',
    cols: { id: 'uuid', ownerUserId: 'uuid?', type: 'str', currency: 'str', archivedAt: 'date?', createdAt: 'date?' },
    users: { ownerUserId: 'null' },
  },
  credit_cards: {
    delegate: 'creditCard',
    id: 'accountId',
    cols: { accountId: 'uuid', closingDay: 'int', dueDay: 'int' },
    refs: { accountId: { table: 'accounts' } },
  },
  credit_card_statements: {
    delegate: 'creditCardStatement',
    id: 'id',
    cols: { id: 'uuid', creditCardId: 'uuid', periodStart: 'date', closingDate: 'date', dueDate: 'date', status: 'str' },
    refs: { creditCardId: { table: 'credit_cards' } },
  },
  categories: {
    delegate: 'category',
    id: 'id',
    cols: { id: 'uuid', parentId: 'uuid?', kind: 'str', budgetGroup: 'str?', systemKey: 'str?', archivedAt: 'date?' },
    refs: { parentId: { table: 'categories' } },
    selfRef: 'parentId',
  },
  assets: {
    delegate: 'asset',
    id: 'id',
    cols: { id: 'uuid', assetClass: 'str', currency: 'str', symbol: 'str?', name: 'str?', market: 'str?', priceProviderKey: 'str?' },
  },
  manual_asset_prices: {
    delegate: 'manualAssetPrice',
    id: 'id',
    cols: { id: 'uuid', assetId: 'uuid', date: 'date' },
    refs: { assetId: { table: 'assets', allowGlobal: true } },
  },
  household_exchange_rates: {
    delegate: 'householdExchangeRate',
    id: 'id',
    cols: { id: 'uuid', base: 'str', quote: 'str', rateType: 'str', date: 'date' },
  },
  recurring_rules: {
    delegate: 'recurringRule',
    id: 'id',
    cols: {
      id: 'uuid', accountId: 'uuid', categoryId: 'uuid?', type: 'str', frequency: 'str', interval: 'int', dayOfMonth: 'int?',
      startDate: 'date', endDate: 'date?', nextRunOn: 'date', autoPost: 'bool', isSalary: 'bool', active: 'bool', createdAt: 'date?',
    },
    refs: { accountId: { table: 'accounts' }, categoryId: { table: 'categories' } },
  },
  transactions: {
    delegate: 'transaction',
    id: 'id',
    cols: {
      id: 'uuid', accountId: 'uuid', categoryId: 'uuid?', type: 'str', status: 'str', date: 'date', transferGroupId: 'uuid?',
      recurringRuleId: 'uuid?', createdById: 'uuid', createdAt: 'date?',
    },
    refs: { accountId: { table: 'accounts' }, categoryId: { table: 'categories' }, recurringRuleId: { table: 'recurring_rules' } },
    users: { createdById: 'self' },
  },
  transaction_splits: {
    delegate: 'transactionSplit',
    id: 'id',
    cols: { id: 'uuid', transactionId: 'uuid', userId: 'uuid', settledAt: 'date?' },
    refs: { transactionId: { table: 'transactions' } },
    users: { userId: 'self' },
  },
  budgets: {
    delegate: 'budget',
    id: 'id',
    cols: { id: 'uuid', year: 'int', month: 'int', method: 'str', currency: 'str' },
  },
  budget_items: {
    delegate: 'budgetItem',
    id: 'id',
    cols: { id: 'uuid', budgetId: 'uuid', categoryId: 'uuid', rollover: 'bool', alertThreshold: 'int' },
    refs: { budgetId: { table: 'budgets' }, categoryId: { table: 'categories' } },
  },
  debts: {
    delegate: 'debt',
    id: 'id',
    cols: {
      id: 'uuid', accountId: 'uuid?', kind: 'str', currency: 'str', rateType: 'str', amortization: 'str', termMonths: 'int?',
      startDate: 'date', paymentDay: 'int?', status: 'str', createdAt: 'date?',
    },
    refs: { accountId: { table: 'accounts' } },
  },
  debt_payments: {
    delegate: 'debtPayment',
    id: 'id',
    cols: { id: 'uuid', debtId: 'uuid', transactionId: 'uuid?', date: 'date' },
    refs: { debtId: { table: 'debts' }, transactionId: { table: 'transactions' } },
  },
  installment_plans: {
    delegate: 'installmentPlan',
    id: 'id',
    cols: { id: 'uuid', creditCardId: 'uuid', transactionId: 'uuid', installmentsCount: 'int', interestFree: 'bool', firstStatementOn: 'date' },
    refs: { creditCardId: { table: 'credit_cards' }, transactionId: { table: 'transactions' } },
  },
  card_installments: {
    delegate: 'cardInstallment',
    id: 'id',
    cols: { id: 'uuid', planId: 'uuid', number: 'int', dueMonth: 'date', statementId: 'uuid?' },
    refs: { planId: { table: 'installment_plans' }, statementId: { table: 'credit_card_statements' } },
  },
  savings_goals: {
    delegate: 'savingsGoal',
    id: 'id',
    cols: { id: 'uuid', accountId: 'uuid?', kind: 'str', currency: 'str', targetDate: 'date?', priority: 'int', status: 'str', createdAt: 'date?' },
    refs: { accountId: { table: 'accounts' } },
  },
  goal_contributions: {
    delegate: 'goalContribution',
    id: 'id',
    cols: { id: 'uuid', goalId: 'uuid', transactionId: 'uuid?', date: 'date' },
    refs: { goalId: { table: 'savings_goals' }, transactionId: { table: 'transactions' } },
  },
  investment_transactions: {
    delegate: 'investmentTransaction',
    id: 'id',
    cols: { id: 'uuid', accountId: 'uuid', assetId: 'uuid', cashTransactionId: 'uuid?', type: 'str', date: 'date', createdAt: 'date?' },
    refs: { accountId: { table: 'accounts' }, assetId: { table: 'assets', allowGlobal: true }, cashTransactionId: { table: 'transactions' } },
  },
  fixed_term_deposits: {
    delegate: 'fixedTermDeposit',
    id: 'id',
    cols: {
      id: 'uuid', accountId: 'uuid', currency: 'str', rateType: 'str', startDate: 'date', maturityDate: 'date', autoRenew: 'bool', status: 'str',
      createdAt: 'date?',
    },
    refs: { accountId: { table: 'accounts' } },
  },
  financial_health_scores: { delegate: 'financialHealthScore', id: 'id', cols: { id: 'uuid', date: 'date' } },
  milestone_completions: { delegate: 'milestoneCompletion', id: 'id', cols: { id: 'uuid', completedAt: 'date' } },
  net_worth_snapshots: { delegate: 'netWorthSnapshot', id: 'id', cols: { id: 'uuid', date: 'date', currency: 'str' } },
  reminders: {
    delegate: 'reminder',
    id: 'id',
    cols: { id: 'uuid', createdById: 'uuid', sourceId: 'uuid?', remindAt: 'date', firedAt: 'date?' },
    users: { createdById: 'self' },
  },
};

export const BACKUP_TABLE_NAMES = Object.keys(BACKUP_TABLES);

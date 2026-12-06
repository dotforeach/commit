import { PieChart } from '../../shared/pie-chart';
import { toSlices } from '../../shared/pie';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { InstallCard } from '../../shared/install-card';
import { HomeReceiptsCard } from '../receipts/home-receipts-card';
import { Component, computed, inject, resource, type OnInit } from '@angular/core';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSnackBar } from '@angular/material/snack-bar';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { Router, RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import type { HouseholdPayload } from '../../core/api/api.types';
import { AuthService } from '../../core/auth/auth.service';
import { decryptPayload, payloadAad } from '../../core/crypto/aead';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { PqMigrationService } from '../../core/crypto/pq-migration.service';
import { fromBase64 } from '../../core/crypto/sodium';
import { SessionService } from '../../core/session/session.service';
import { AccountsService } from '../accounts/accounts.service';
import { CategoriesService } from '../categories/categories.service';
import { PendingList } from '../recurring/pending-list/pending-list';
import { RecurringService } from '../recurring/recurring.service';
import { computeBudget } from '../budget/budget-math';
import { NetWorthService } from '../networth/net-worth.service';
import { ProgressService } from '../progress/progress.service';
import { NotificationsService } from '../notifications/notifications.service';
import { ReminderPlannerService } from '../notifications/reminder-planner.service';
import { RatesService } from '../rates/rates.service';
import { BudgetsService } from '../budget/budgets.service';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { formatMoney, ratioOf } from '../../core/money/decimal';
import { toMoneyString } from '../savings/savings-format';
import { TransactionsService } from '../transactions/transactions.service';

@Component({
  selector: 'app-home',
  imports: [PieChart, InstallCard, HomeReceiptsCard, MatProgressBarModule, PendingList, RouterLink, TranslocoDirective, MatButtonModule, MatCardModule, MatIconModule],
  templateUrl: './home.html',
  styleUrl: './home.scss',
})
export class Home implements OnInit {
  private readonly session = inject(SessionService);
  /** Migración poscuántica a medias: falta sellar con la frase (aviso en Inicio). */
  readonly pqStatus = inject(PqMigrationService).status;
  private readonly vault = inject(KeyVaultService);
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly accounts = inject(AccountsService);
  private readonly categories = inject(CategoriesService);
  private readonly transactions = inject(TransactionsService);
  private readonly recurring = inject(RecurringService);
  private readonly snack = inject(MatSnackBar);
  private readonly budgets = inject(BudgetsService);
  private readonly currencies = inject(CurrenciesService);
  private readonly rates = inject(RatesService);
  private readonly netWorthService = inject(NetWorthService);
  readonly progress = inject(ProgressService);
  private readonly planner = inject(ReminderPlannerService);
  private readonly notifications = inject(NotificationsService);
  private readonly transloco = inject(TranslocoService);
  private readonly hh = inject(HouseholdContextService);

  readonly me = this.session.me;
  readonly displayName = computed(() => this.me()?.user.displayName ?? '');

  /** Nombres de los hogares, descifrados en el navegador con la clave de cada hogar. */
  readonly households = resource({
    params: () => this.me() ?? undefined, // undefined: el resource espera hasta tener sesión
    loader: async ({ params: me }) =>
      Promise.all(
        me.households
          .filter((h) => h.status === 'ACTIVE')
          .map(async (h) => {
            const payload = await decryptPayload<HouseholdPayload>(
              await fromBase64(h.payload),
              this.vault.householdKey(h.id, h.keyVersion),
              payloadAad('households', h.id, h.id, h.keyVersion),
            );
            return { id: h.id, name: payload.name, baseCurrency: h.baseCurrency, role: h.role };
          }),
      ),
  });

  /**
   * Gastos del mes por categoría (subcategorías dentro de su categoría), en la moneda principal.
   * Lo que no se puede convertir (sin cotización) queda fuera.
   */
  readonly spendingByCategory = computed(() => {
    const now = new Date();
    const month = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
    const base = this.hh.baseCurrency();
    const accounts = new Map(this.accounts.accounts().map((a) => [a.id, a.currency]));
    const cats = this.categories.byId();
    const converter = this.rates.converter();
    const totals = new Map<string, number>();
    for (const tx of this.transactions.transactions()) {
      if (tx.type !== 'EXPENSE' || !tx.date.startsWith(month)) continue;
      const amount = converter.convert(tx.amount, accounts.get(tx.accountId) ?? base, base);
      if (amount === null) continue;
      const cat = tx.categoryId ? cats.get(tx.categoryId) : undefined;
      const top = cat?.parentId ? cats.get(cat.parentId) ?? cat : cat;
      const label: string = top?.name || this.transloco.translate<string>('home.spending.uncategorized');
      totals.set(label, (totals.get(label) ?? 0) + Number(amount));
    }
    const slices = toSlices([...totals].map(([label, value]) => ({ label, value })), this.transloco.translate('home.spending.other'));
    return slices.length ? { slices, currency: this.currencies.get(base) } : null;
  });
  readonly formatBase = (v: number) => formatMoney(v.toFixed(2), this.currencies.get(this.hh.baseCurrency()));

  /** Presupuesto del mes en curso: cuánto se gastó y cuántas categorías se pasaron. */
  readonly budgetSummary = computed(() => {
    const now = new Date();
    const b = this.budgets.budgets().find((x) => x.year === now.getFullYear() && x.month === now.getMonth() + 1);
    if (!b || b.items.length === 0) return null;
    const accounts = this.accounts.accounts();
    const p = computeBudget(b, {
      transactions: this.transactions.transactions(),
      currencyOfAccount: (id) => accounts.find((a) => a.id === id)?.currency,
      categoriesById: this.categories.byId(),
      budgets: this.budgets.budgets(),
      convert: (amount, from, to) => this.rates.converter().convert(amount, from, to),
    });
    const currency = this.currencies.get(b.currency);
    return {
      spent: formatMoney(p.totalSpent, currency),
      total: formatMoney(p.totalAvailable, currency),
      value: Math.min(100, Math.round(ratioOf(p.totalSpent, p.totalAvailable) * 100)),
      over: p.items.filter((i) => i.status === 'over').length,
      warning: p.items.filter((i) => i.status === 'warning').length,
    };
  });

  /** Patrimonio neto en la moneda principal (estimado con las cotizaciones). */
  readonly netWorth = computed(() => {
    const nw = this.netWorthService.netWorth();
    const c = this.currencies.get(nw.currency);
    const f = (n: number) => formatMoney(toMoneyString(n), c);
    return { total: f(nw.total), assets: f(nw.assets), liabilities: f(nw.liabilities), missing: nw.missing, usd: this.rates.usdRateType(), ars: this.rates.usesArs(), negative: nw.total < 0 };
  });

  /** Al entrar: registra los recurrentes automáticos vencidos y deja visibles los pendientes. */
  async ngOnInit() {
    try {
      await Promise.all([this.accounts.load(), this.categories.ensureLoaded(), this.transactions.ensureLoaded(), this.budgets.ensureLoaded(), this.netWorthService.ensureLoaded()]);
      await this.progress.ensureLoaded();
      const created = await this.recurring.processDue();
      void this.progress.record().catch(() => undefined);
      void this.planner.plan().catch(() => undefined);
      void this.notifications.load().catch(() => undefined);
      if (created > 0) this.snack.open(this.transloco.translate('recurring.autoPosted', { n: created }), undefined, { duration: 4000 });
    } catch {
      // El inicio sigue funcionando aunque falle; las otras pantallas muestran su error.
    }
  }

  async logout() {
    await this.vault.lock();
    await this.auth.logout();
    this.session.clear();
    await this.router.navigate(['/ingresar']);
  }
}

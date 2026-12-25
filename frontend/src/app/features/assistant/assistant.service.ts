import { HttpErrorResponse } from '@angular/common/http';
import { Injectable, effect, inject, signal, untracked } from '@angular/core';
import { v7 as uuidv7 } from 'uuid';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { toBase64 } from '../../core/crypto/sodium';
import { todayIso } from '../../core/dates/dates';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { subDecimals } from '../../core/money/decimal';
import { AccountsService } from '../accounts/accounts.service';
import type { PreparedFile } from '../attachments/attachment-files';
import { AttachmentsService } from '../attachments/attachments.service';
import { BudgetsService } from '../budget/budgets.service';
import { BusinessService } from '../business/business.service';
import { InstallmentsService } from '../cards/installments.service';
import { CategoriesService } from '../categories/categories.service';
import { DebtsService } from '../debts/debts.service';
import { RatesService } from '../rates/rates.service';
import { RecurringService } from '../recurring/recurring.service';
import { SavingsService } from '../savings/savings.service';
import { TransactionsService } from '../transactions/transactions.service';
import { AiError, newChat, systemPrompt, type AiChat, type ChatImage, type RunTool } from './ai-chat';
import { AssistantStore, MAX_USAGE_ENTRIES, defaultSettings, modelOf, ready, type AiSettings, type AiUsageEntry } from './assistant-store';
import { buildDraft, type AiDraft } from './drafts';
import { AiHistoryService, conversationTitle, type SavedDraft, type SavedMessage } from './history.service';
import { BUSINESS_TOOLS, DOCUMENT_TOOLS, FINANCE_TOOLS, PROPOSAL_TOOLS, runTool, type FinanceData } from './tools';

export interface ChatMessage {
  /** Id en el historial. */
  id: string;
  mine: boolean;
  text: string;
  error?: boolean;
  /** Foto recién enviada (solo en memoria). */
  image?: string;
  photo?: boolean;
  drafts: AiDraft[];
  /** Propuestas de una conversación recuperada. */
  past: SavedDraft[];
  tokens?: { input: number; output: number };
}

/** Cuántos intercambios anteriores se le repiten al modelo al retomar una conversación. */
const RESUMED_EXCHANGES = 20;

/**
 * La conversación en pantalla. Se borra al bloquear, cambiar de hogar o de configuración; lo hablado
 * queda en el historial cifrado.
 */
@Injectable({ providedIn: 'root' })
export class AssistantService {
  private readonly household = inject(HouseholdContextService);
  private readonly store = inject(AssistantStore);
  private readonly history = inject(AiHistoryService);
  private readonly accounts = inject(AccountsService);
  private readonly categories = inject(CategoriesService);
  private readonly transactions = inject(TransactionsService);
  private readonly rates = inject(RatesService);
  private readonly budgets = inject(BudgetsService);
  private readonly debts = inject(DebtsService);
  private readonly savings = inject(SavingsService);
  private readonly recurring = inject(RecurringService);
  private readonly installments = inject(InstallmentsService);
  private readonly business = inject(BusinessService);
  private readonly attachments = inject(AttachmentsService);

  readonly settings = signal<AiSettings | null>(null);
  readonly usage = signal<AiUsageEntry[]>([]);
  readonly messages = signal<ChatMessage[]>([]);
  readonly busy = signal(false);
  /** No se pudo guardar algo en el historial. */
  readonly unsaved = signal(false);

  private chat: AiChat | null = null;
  private epoch = 0;
  private draftId = 0;
  private readonly photos = new Map<number, PreparedFile>();
  /** Lo que pasó con las propuestas, para contárselo al modelo en la siguiente pregunta. */
  private events: string[] = [];
  private conversationId: string | null = null;
  private seed: { role: string; content: string }[] = [];
  /** Conversaciones que ya existen en el servidor; si crearla falló, se reintenta. */
  private readonly stored = new Set<string>();
  /** Las escrituras del historial van en orden: primero la conversación, luego sus cambios. */
  private writes: Promise<void> = Promise.resolve();

  constructor() {
    const vault = inject(KeyVaultService);
    let seen = vault.generation();
    effect(() => {
      const generation = vault.generation();
      // La primera corrida no es un cambio: no debe descartar la carga que ya empezó.
      if (generation === seen) return;
      seen = generation;
      untracked(() => {
        this.reset();
        this.settings.set(null);
        this.usage.set([]);
      });
    });
  }

  async load() {
    const epoch = this.epoch;
    const [settings, usage] = await Promise.all([this.store.read<AiSettings>('settings'), this.store.read<AiUsageEntry[]>('usage')]);
    if (epoch !== this.epoch) return;
    this.settings.set({ ...defaultSettings(), ...settings });
    this.usage.set(usage ?? []);
  }

  /** Guarda la configuración; cambiarla empieza una conversación nueva. */
  async saveSettings(s: AiSettings) {
    await this.store.write('settings', s);
    this.settings.set(s);
    this.reset();
  }

  /** Borra claves, modelos, la aceptación del aviso y el consumo. El historial se borra aparte. */
  async disable() {
    await this.clearUsage();
    await this.saveSettings(defaultSettings());
  }

  async clearUsage() {
    await this.store.write('usage', []);
    this.usage.set([]);
  }

  reset() {
    this.epoch++;
    this.chat = null;
    this.photos.clear();
    this.events = [];
    this.seed = [];
    this.conversationId = null;
    this.messages.set([]);
    this.busy.set(false);
    this.unsaved.set(false);
  }

  /** Retoma una conversación guardada. */
  async open(conversationId: string) {
    await this.writes;
    const saved = await this.history.messages(conversationId);
    this.reset();
    this.conversationId = conversationId;
    this.stored.add(conversationId);
    for (let i = 0; i + 1 < saved.length; i++) {
      const q = saved[i], a = saved[i + 1];
      if (q.role === 'user' && a.role === 'assistant' && !a.error) this.seed.push({ role: 'user', content: q.text }, { role: 'assistant', content: a.text });
    }
    this.seed = this.seed.slice(-RESUMED_EXCHANGES * 2);
    this.events = saved.flatMap((m) => m.drafts ?? []).map((d) => `La propuesta de "${d.description}" por ${d.amount} ${d.currency} ${d.status === 'saved' ? 'se guardó' : 'no se guardó'}.`);
    this.messages.set(saved.map((m) => ({ id: m.id, mine: m.role === 'user', text: m.text, error: m.error, photo: m.photo, drafts: [], past: m.drafts ?? [], tokens: m.usage })));
  }

  /** La conversación se borró del historial. */
  forget(conversationId?: string) {
    if (!conversationId || conversationId === this.conversationId) this.reset();
  }

  async send(question: string, file?: PreparedFile | null) {
    const q = question.trim() || (file ? 'Registra este comprobante.' : '');
    const settings = this.settings();
    if (!q || this.busy() || !settings || !ready(settings)) return;
    const epoch = this.epoch;
    const image: ChatImage | undefined = file ? { data: await toBase64(file.bytes), mime: file.mime as ChatImage['mime'] } : undefined;
    const asking: ChatMessage = { id: uuidv7(), mine: true, text: q, drafts: [], past: [], ...(image ? { image: `data:${image.mime};base64,${image.data}`, photo: true } : {}) };
    this.messages.update((l) => [...l, asking]);
    this.busy.set(true);
    const canWrite = this.household.canWrite();
    if (!this.chat) {
      this.chat = newChat(settings.provider, {
        apiKey: settings.keys[settings.provider]!,
        model: modelOf(settings),
        system: systemPrompt(todayIso(), canWrite, settings.business),
        tools: [...FINANCE_TOOLS, ...(settings.business ? BUSINESS_TOOLS : []), ...(canWrite ? PROPOSAL_TOOLS : []), ...(canWrite && settings.business ? DOCUMENT_TOOLS : [])],
        zeroRetention: settings.zeroRetention,
      });
      this.chat.history.push(...this.seed);
    }
    const chat = this.chat;
    const drafts: AiDraft[] = [];
    let text: string;
    let failed = false;
    let asked = false;
    try {
      const data = await this.data(settings.business);
      if (epoch !== this.epoch) return; // se bloqueó o se reinició mientras cargaba
      const note = this.events.length ? `[Nota de la app: ${this.events.join(' ')}]\n` : '';
      asked = true;
      const run: RunTool = (name, input) => {
        if (!canWrite || !name.startsWith('propose_') || !chat.tools.some((t) => t.name === name)) return runTool(data, name, input);
        drafts.push(buildDraft(++this.draftId, name, input, data));
        return 'Propuesta mostrada a la persona. Todavía NO está guardada: pídele que la revise y toque Guardar.';
      };
      text = await chat.ask(`${note}${q}`, run, image);
      this.events = [];
    } catch (e) {
      text = e instanceof AiError ? e.message : 'No se pudieron leer tus datos. Inténtalo de nuevo.';
      failed = true;
      drafts.length = 0;
    }
    // Se anota aunque la conversación se haya borrado: los tokens ya se gastaron.
    let tokens: ChatMessage['tokens'];
    if (asked && chat.rounds.length) {
      const entry: AiUsageEntry = { at: new Date().toISOString(), question: q.length > 160 ? `${q.slice(0, 160)}…` : q, model: chat.model, rounds: [...chat.rounds], failed, photo: !!image };
      tokens = { input: entry.rounds.reduce((s, r) => s + r.input, 0), output: entry.rounds.reduce((s, r) => s + r.output, 0) };
      const usage = [entry, ...this.usage()].slice(0, MAX_USAGE_ENTRIES);
      await this.store.write('usage', usage).then(() => this.usage.set(usage), () => undefined);
    }
    if (epoch !== this.epoch) return;
    if (drafts.length) {
      // Una propuesta nueva suele corregir la anterior: se retira para no guardar dos veces.
      for (const d of this.drafts().filter((x) => x.status === 'pending')) this.updateDraft({ ...d, status: 'discarded' });
      if (file) for (const d of drafts) this.photos.set(d.id, file);
    }
    const reply: ChatMessage = { id: uuidv7(), mine: false, text, error: failed, drafts, past: [], tokens };
    this.messages.update((l) => [...l, reply]);
    this.busy.set(false);
    await this.record(asking, reply);
  }

  private drafts() {
    return this.messages().flatMap((m) => m.drafts);
  }
  private draft(id: number) {
    return this.drafts().find((d) => d.id === id);
  }

  updateDraft(draft: AiDraft) {
    let changed: ChatMessage | undefined;
    this.messages.update((list) => list.map((m) => (m.drafts.some((d) => d.id === draft.id) ? (changed = { ...m, drafts: m.drafts.map((d) => (d.id === draft.id ? draft : d)) }) : m)));
    const conversation = this.conversationId;
    if (changed && conversation && draft.status !== 'saving') {
      const base = this.history.base(), message = this.saved(changed);
      void this.persist(() => this.history.update(base, conversation, message));
    }
  }

  discard(id: number) {
    const d = this.draft(id);
    if (d?.status !== 'pending') return;
    this.updateDraft({ ...d, status: 'discarded' });
    this.events.push(`La persona descartó la propuesta "${d.description}".`);
  }

  /** La propuesta se guardó desde el editor completo (documentos de Negocio). */
  markSaved(id: number) {
    const d = this.draft(id);
    if (d?.status !== 'pending') return;
    this.events.push(`La persona guardó el borrador para "${d.description}" (pudo cambiarlo antes).`);
    this.updateDraft({ ...d, status: 'saved' });
  }

  /** Junto con `markSaved`, el único camino que escribe: se llama desde el botón Guardar. */
  async confirm(id: number) {
    const d = this.draft(id);
    if (d?.status !== 'pending' || !this.household.canWrite()) return;
    const epoch = this.epoch;
    const photo = this.photos.get(id);
    const conversation = this.conversationId, base = this.history.base();
    const message = this.messages().find((m) => m.drafts.some((x) => x.id === id));
    this.updateDraft({ ...d, status: 'saving', note: null });
    let owner: { transactionId: string } | { debtId: string } | null = null;
    try {
      owner = await this.write(d);
    } catch (e) {
      if (epoch !== this.epoch) return;
      const reason = e instanceof AiError ? e.message : e instanceof HttpErrorResponse && typeof e.error?.message === 'string' ? e.error.message : 'No se pudo guardar.';
      this.updateDraft({ ...d, status: 'pending', note: `${reason} Revisa que no se haya guardado antes de reintentar.` });
      return;
    }
    let note: string | null = null;
    if (photo && owner) await this.attachments.add(owner, photo).catch(() => (note = 'Se guardó, pero no se pudo adjuntar la foto.'));
    if (epoch !== this.epoch) {
      // Ya se guardó aunque la conversación no esté en pantalla: que el historial no diga lo contrario.
      if (conversation && message) {
        const done = this.saved({ ...message, drafts: message.drafts.map((x) => (x.id === id ? { ...x, status: 'saved' as const } : x)) });
        // Con otro hogar activo no se puede cifrar para el anterior.
        await this.persist(async () => {
          if (this.history.base() === base) await this.history.update(base, conversation, done);
        });
      }
      return;
    }
    this.events.push(`La persona guardó "${d.description}" por ${d.amount} ${d.currency} con fecha ${d.date}.`);
    this.updateDraft({ ...d, status: 'saved', note });
  }

  private async write(d: AiDraft): Promise<{ transactionId: string } | { debtId: string } | null> {
    if (d.kind === 'expense' || d.kind === 'income') {
      const transactionId = await this.transactions.createSingle({ type: d.kind === 'income' ? 'INCOME' : 'EXPENSE', accountId: d.accountId!, categoryId: d.categoryId ?? null, date: d.date, amount: d.amount, description: d.description, notes: null });
      return { transactionId };
    }
    if (d.kind === 'transfer') {
      const transactionId = await this.transactions.createTransfer({ fromAccountId: d.accountId!, toAccountId: d.toAccountId!, date: d.date, amountOut: d.amount, amountIn: d.amountIn!, description: d.description, notes: null });
      return { transactionId };
    }
    if (d.kind === 'debt') {
      const debtId = await this.debts.create(
        { accountId: null, kind: d.debtKind!, currency: d.currency, name: d.description, lender: d.lender ?? null, originalAmount: d.amount, annualRate: null, indexName: null, minimumPayment: null, critical: null, rateType: 'NONE', amortization: 'FRENCH', termMonths: null, startDate: d.date, paymentDay: null, status: 'ACTIVE' },
        d.accountId ? { accountId: d.accountId, description: `Préstamo: ${d.description}` } : undefined,
      );
      return { debtId };
    }
    if (d.kind === 'debtPayment') {
      // Se lee de nuevo: el saldo y la revisión pueden haber cambiado desde la propuesta.
      await this.debts.load();
      const debt = this.debts.debts().find((x) => x.id === d.debtId);
      if (!debt) throw new AiError('Esa deuda ya no existe.');
      await this.categories.ensureLoaded();
      const transactionId = await this.debts.addPayment(debt, {
        date: d.date,
        accountId: d.accountId!,
        categoryId: this.categories.categories().find((c) => c.systemKey === 'debt.payments')?.id ?? null,
        amount: d.amount,
        principalPart: d.interest ? subDecimals(d.amount, d.interest) : null,
        interestPart: d.interest ?? null,
        description: `Pago de ${debt.name}`,
      });
      // El pago ya quedó guardado: si esto falla no se reporta, para que no se registre dos veces.
      await this.debts.syncStatus(debt.id).catch(() => null);
      return { transactionId };
    }
    if (!this.settings()?.business) throw new AiError('Los documentos de Negocio están bloqueados.');
    await this.business.load();
    const issuer = this.business.issuer();
    if (!this.business.entitled() || !issuer) throw new AiError('Necesitas el perfil del negocio y el plan Emprendedor vigente.');
    const doc = d.doc!;
    const client = this.business.clients().find((c) => c.id === doc.clientId);
    const party = (p: { name: string; taxId: string; email: string; phone: string; address: string } | undefined, name: string) => ({ name: p?.name ?? name, taxId: p?.taxId ?? '', email: p?.email ?? '', phone: p?.phone ?? '', address: p?.address ?? '' });
    await this.business.createDocument({ kind: d.kind === 'quote' ? 'QUOTE' : 'INVOICE', clientId: client?.id ?? null, issueDate: d.date, dueDate: doc.dueDate, currency: d.currency, issuer: party(issuer, ''), client: party(client, doc.clientName), items: doc.items, notes: doc.notes, terms: doc.terms, paidAt: null, transactionId: null });
    return null;
  }

  /** Foto de los datos: lo que ya está cargado más lo que falte; lo opcional que falle queda en null. */
  private async data(allowBusiness: boolean): Promise<FinanceData> {
    const optional = async <T>(load: () => Promise<unknown>, read: () => T): Promise<T | null> => {
      try {
        await load();
        return read();
      } catch {
        return null;
      }
    };
    await Promise.all([this.accounts.load(), this.categories.ensureLoaded(), this.transactions.load(), this.rates.ensureLoaded()]);
    const [budgets, debts, saved, recurring, installmentPlans, business] = await Promise.all([
      optional(() => this.budgets.ensureLoaded(), () => this.budgets.budgets()),
      optional(() => this.debts.load(), () => this.debts.debts()),
      optional(() => this.savings.ensureLoaded(), () => ({ goals: this.savings.goals(), deposits: this.savings.deposits(), investments: { assets: this.savings.assets(), prices: this.savings.prices(), trades: this.savings.trades() } })),
      optional(() => this.recurring.load(), () => this.recurring.rules()),
      optional(() => this.installments.ensureLoaded(), () => this.installments.plans()),
      allowBusiness ? optional(() => this.business.load(), () => ({ entitled: this.business.entitled(), issuer: this.business.issuer(), clients: this.business.clients(), documents: this.business.documents() })) : null,
    ]);
    return {
      baseCurrency: this.household.baseCurrency(),
      today: todayIso(),
      accounts: this.accounts.accounts(),
      categories: this.categories.categories(),
      transactions: this.transactions.transactions(),
      converter: this.rates.converter(),
      budgets,
      debts,
      goals: saved?.goals ?? null,
      deposits: saved?.deposits ?? null,
      investments: saved?.investments ?? null,
      recurring,
      installmentPlans,
      allowBusiness,
      business,
    };
  }

  private saved(m: ChatMessage): SavedMessage {
    const drafts: SavedDraft[] = [...m.past, ...m.drafts.map((d) => ({ kind: d.kind, amount: d.amount, currency: d.currency, description: d.description, status: d.status === 'saved' || d.status === 'discarded' ? d.status : ('pending' as const) }))];
    return { id: m.id, role: m.mine ? 'user' : 'assistant', text: m.text, ...(m.error ? { error: true } : {}), ...(m.photo ? { photo: true } : {}), ...(drafts.length ? { drafts } : {}), ...(m.tokens ? { usage: m.tokens } : {}) };
  }

  /** Guarda el intercambio; crea la conversación la primera vez. */
  private record(question: ChatMessage, answer: ChatMessage) {
    const id = (this.conversationId ??= uuidv7());
    const base = this.history.base();
    const messages = [this.saved(question), this.saved(answer)];
    return this.persist(async () => {
      if (!this.stored.has(id)) {
        await this.history.create(base, id, conversationTitle(question.text));
        this.stored.add(id);
      }
      await this.history.append(base, id, messages);
    });
  }

  private persist(write: () => Promise<void>) {
    const epoch = this.epoch;
    this.writes = this.writes.then(write).catch(() => {
      if (epoch === this.epoch) this.unsaved.set(true);
    });
    return this.writes;
  }
}

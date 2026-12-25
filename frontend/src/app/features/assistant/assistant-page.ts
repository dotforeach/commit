import { DatePipe, DecimalPipe } from '@angular/common';
import { Component, computed, effect, inject, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { todayIso } from '../../core/dates/dates';
import { formatMoney } from '../../core/money/decimal';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { confirmDialog } from '../../shared/confirm-dialog/confirm-dialog';
import { AttachmentError, prepareFile, type PreparedFile } from '../attachments/attachment-files';
import { AiError, listModels, PROVIDERS, type AiProvider } from './ai-chat';
import { AI_CONSENT_VERSION, accepted, modelOf, ready, type AiSettings, type AiUsageEntry } from './assistant-store';
import { AssistantService } from './assistant.service';
import { AiDraftCard } from './draft-card';
import { AiHistoryService, type ConversationInfo } from './history.service';

type Tab = 'chat' | 'history' | 'usage' | 'settings';

const DISCLAIMER = ['data', 'photos', 'shared', 'provider', 'history', 'key', 'errors', 'own'];
const SUGGESTIONS = ['s1', 's2', 's3'];

/** Asistente IA: la persona usa su propia clave; el navegador habla directo con el proveedor. */
@Component({
  selector: 'app-assistant-page',
  imports: [
    AiDraftCard,
    DatePipe,
    DecimalPipe,
    FormsModule,
    TranslocoDirective,
    MatButtonModule,
    MatButtonToggleModule,
    MatCheckboxModule,
    MatFormFieldModule,
    MatIconModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSlideToggleModule,
  ],
  styles: `
    .page { max-width: 820px; margin: 0 auto; padding: 24px 16px; }
    .meta { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }
    mat-button-toggle-group { margin-bottom: 16px; max-width: 100%; }
    .bubble { width: fit-content; max-width: 85%; padding: 10px 14px; border-radius: 16px; margin: 0 0 10px; white-space: pre-wrap; overflow-wrap: anywhere; background: var(--mat-sys-surface-container-high); }
    .bubble.mine { margin-left: auto; background: var(--mat-sys-primary-container); color: var(--mat-sys-on-primary-container); }
    .bubble.error { background: var(--mat-sys-error-container); color: var(--mat-sys-on-error-container); }
    .bubble img { display: block; max-height: 180px; max-width: 100%; border-radius: 10px; margin-bottom: 8px; }
    .bubble small { display: block; margin-top: 6px; opacity: 0.75; }
    .past { border: 1px solid var(--mat-sys-outline-variant); border-radius: 16px; padding: 10px 14px; margin: 0 0 12px; }
    .ask { display: flex; gap: 8px; align-items: flex-start; position: sticky; bottom: 0; background: var(--mat-sys-surface); padding-top: 8px; }
    .ask mat-form-field { flex: 1; }
    .ask button { margin-top: 8px; }
    .suggestions { display: flex; flex-direction: column; gap: 8px; margin: 8px 0 16px; }
    .row { display: flex; gap: 12px; align-items: center; padding: 10px 0; border-bottom: 1px solid var(--mat-sys-outline-variant); }
    .row .grow { flex: 1; min-width: 0; text-align: left; background: none; border: 0; padding: 0; font: inherit; color: inherit; cursor: pointer; overflow-wrap: anywhere; }
    .full { width: 100%; }
    .notice { padding: 12px 16px; border-radius: 12px; background: var(--mat-sys-tertiary-container); color: var(--mat-sys-on-tertiary-container); }
    .alert { color: var(--mat-sys-error); }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'asistente'">
      <section class="page">
        <h2>{{ t('title') }}</h2>

        @if (settings(); as s) {
          <mat-button-toggle-group [value]="tab()" (change)="show($event.value)" [hideSingleSelectionIndicator]="true" [attr.aria-label]="t('title')">
            <mat-button-toggle value="chat">{{ t('tabs.chat') }}</mat-button-toggle>
            <mat-button-toggle value="history" data-testid="ai-tab-history">{{ t('tabs.history') }}</mat-button-toggle>
            <mat-button-toggle value="usage">{{ t('tabs.usage') }}</mat-button-toggle>
            <mat-button-toggle value="settings" data-testid="ai-tab-settings">{{ t('tabs.settings') }}</mat-button-toggle>
          </mat-button-toggle-group>

          @switch (tab()) {
            @case ('chat') {
              @if (!isReady(s)) {
                <p>{{ t('intro') }}</p>
                <button mat-flat-button (click)="show('settings')" data-testid="ai-configure">{{ t('configure') }}</button>
              } @else {
                <p class="meta">{{ providerLabel(s) }} · {{ model(s) }}. {{ t('mayFail') }}</p>
              }
              @if (assistant.unsaved()) { <p class="alert" role="alert">{{ t('unsaved') }}</p> }
              @if (asked()) {
                <p class="meta" data-testid="ai-totals">{{ t('conversation', { messages: asked(), input: (spent().input | number), output: (spent().output | number) }) }}</p>
              }
              @if (assistant.messages().length) {
                <button mat-button (click)="assistant.reset()">{{ t('newChat') }}</button>
              } @else if (isReady(s)) {
                <div class="suggestions">
                  @for (key of suggestions; track key) { <button mat-stroked-button (click)="send(t('suggestions.' + key))">{{ t('suggestions.' + key) }}</button> }
                </div>
              }
              <div aria-live="polite">
                @for (m of assistant.messages(); track m.id) {
                  <div class="bubble" [class.mine]="m.mine" [class.error]="m.error" [attr.data-testid]="m.mine ? 'ai-question' : 'ai-answer'">
                    @if (m.image) { <img [src]="m.image" [alt]="t('photo')" /> } @else if (m.photo) { <small>📷 {{ t('sentPhoto') }}</small> }
                    {{ m.text }}
                    @if (m.tokens) { <small>{{ t('tokens', { input: (m.tokens.input | number), output: (m.tokens.output | number) }) }}</small> }
                  </div>
                  @for (d of m.drafts; track d.id) { <app-ai-draft-card [draft]="d" /> }
                  @for (d of m.past; track $index) {
                    <div class="past">
                      <strong>{{ t('draft.kind.' + d.kind) }} · {{ money(d.amount, d.currency) }}</strong>
                      <div>{{ d.description }}</div>
                      <div class="meta">{{ t('draft.past.' + d.status) }}</div>
                    </div>
                  }
                }
              </div>
              @if (assistant.busy()) { <mat-progress-bar mode="indeterminate" /><p class="meta">{{ t('thinking') }}</p> }
              @if (isReady(s)) {
                @if (file(); as f) {
                  <p class="meta">{{ t('photoReady', { name: f.name }) }} <button mat-button (click)="file.set(null)">{{ t('removePhoto') }}</button></p>
                }
                @if (fileError()) { <p class="alert" role="alert">{{ t('errors.photo') }}</p> }
                <div class="ask">
                  <input #picker type="file" accept="image/jpeg,image/png,image/webp" hidden (change)="attach(picker)" />
                  <button mat-icon-button type="button" (click)="picker.click()" [disabled]="assistant.busy()" [attr.aria-label]="t('attach')"><mat-icon fontSet="material-symbols-outlined">photo_camera</mat-icon></button>
                  <mat-form-field subscriptSizing="dynamic">
                    <mat-label>{{ t(canWrite() ? 'askOrRecord' : 'ask') }}</mat-label>
                    <textarea matInput rows="2" [(ngModel)]="question" (keydown.enter)="onEnter($event)" data-testid="ai-input"></textarea>
                  </mat-form-field>
                  <button mat-icon-button (click)="send()" [disabled]="assistant.busy()" [attr.aria-label]="t('send')" data-testid="ai-send"><mat-icon fontSet="material-symbols-outlined">send</mat-icon></button>
                </div>
              }
            }

            @case ('history') {
              @if (historyError()) { <p class="alert" role="alert">{{ t('errors.history') }}</p> }
              @if (conversations() === null && !historyError()) { <mat-progress-bar mode="indeterminate" /> }
              @if (conversations(); as list) {
                @if (!list.length) { <p>{{ t('noHistory') }}</p> }
                @for (c of list; track c.id) {
                  <div class="row">
                    <button type="button" class="grow" (click)="resume(c)" data-testid="ai-conversation">{{ c.title }}<br /><span class="meta">{{ c.updatedAt | date: 'dd/MM/yyyy HH:mm' }}</span></button>
                    <button mat-icon-button (click)="remove(c)" [attr.aria-label]="t('delete')"><mat-icon fontSet="material-symbols-outlined">delete</mat-icon></button>
                  </div>
                }
                @if (list.length) { <button mat-button (click)="removeAll()">{{ t('deleteAll') }}</button> }
              }
            }

            @case ('usage') {
              @if (!assistant.usage().length) {
                <p>{{ t('noUsage') }}</p>
              } @else {
                <p>{{ t('usageTotals', { messages: assistant.usage().length, input: (totals().input | number), output: (totals().output | number), cached: (totals().cached | number) }) }}</p>
                <p class="meta">{{ t('usageHint') }}</p>
                @for (e of assistant.usage(); track e.at) {
                  <details class="row">
                    <summary class="grow">{{ e.question }}<br /><span class="meta">{{ e.at | date: 'dd/MM HH:mm' }} · {{ e.model }} · {{ t('tokens', { input: (sum(e, 'input') | number), output: (sum(e, 'output') | number) }) }}</span></summary>
                    @for (r of e.rounds; track $index) {
                      <p class="meta">{{ t('step', { n: $index + 1, input: (r.input | number), output: (r.output | number) }) }} · {{ r.tools.length ? r.tools.join(', ') : t('answer') }}</p>
                    }
                  </details>
                }
                <button mat-button (click)="clearUsage()">{{ t('clearUsage') }}</button>
              }
            }

            @case ('settings') {
              <h3>{{ t('disclaimer.title') }}</h3>
              @for (key of disclaimer; track key) {
                <p><strong>{{ t('disclaimer.' + key + '.title') }}.</strong> {{ t('disclaimer.' + key + '.body') }}</p>
              }
              @if (!isAccepted(s)) {
                <mat-checkbox [(ngModel)]="agreed" data-testid="ai-agree">{{ t('disclaimer.agree') }}</mat-checkbox>
                <div><button mat-flat-button [disabled]="!agreed" (click)="accept(s)" data-testid="ai-accept">{{ t('disclaimer.accept') }}</button></div>
              } @else {
                <p class="meta">{{ t('acceptedOn', { date: s.consentAt }) }}</p>
                <mat-form-field class="full">
                  <mat-label>{{ t('provider') }}</mat-label>
                  <mat-select [ngModel]="provider()" (ngModelChange)="pickProvider($event, s)">
                    @for (p of providerIds; track p) { <mat-option [value]="p">{{ providers[p].label }}</mat-option> }
                  </mat-select>
                </mat-form-field>
                <mat-form-field class="full">
                  <mat-label>{{ t('apiKey') }}</mat-label>
                  <input matInput type="password" autocomplete="off" [(ngModel)]="key" [placeholder]="s.keys[provider()] ? t('savedKey', { tail: s.keys[provider()]!.slice(-4) }) : providers[provider()].keyHint" data-testid="ai-key" />
                </mat-form-field>
                <mat-form-field class="full">
                  <mat-label>{{ t('model') }}</mat-label>
                  <input matInput [(ngModel)]="modelName" list="ai-models" autocomplete="off" data-testid="ai-model" />
                </mat-form-field>
                <datalist id="ai-models">
                  @for (m of models(); track m.id) { <option [value]="m.id">{{ m.name }}</option> }
                </datalist>
                <button mat-button (click)="loadModels(s)">{{ t('loadModels') }}</button>
                @if (provider() === 'openRouter') {
                  <p><mat-slide-toggle [(ngModel)]="zeroRetention">{{ t('zeroRetention') }}</mat-slide-toggle></p>
                  <p class="meta">{{ t('zeroRetentionHint') }}</p>
                }
                <p><mat-slide-toggle [ngModel]="s.business" (ngModelChange)="allowBusiness(s, $event)" data-testid="ai-business">{{ t('business') }}</mat-slide-toggle></p>
                <p class="meta">{{ t('businessHint') }}</p>
                @if (settingsMessage()) { <p class="notice" role="status">{{ settingsMessage() }}</p> }
                <p><button mat-flat-button (click)="saveSettings(s)" data-testid="ai-save-settings">{{ t('saveSettings') }}</button></p>
                <button mat-button (click)="disable()">{{ t('disable') }}</button>
              }
            }
          }
        } @else {
          <mat-progress-bar mode="indeterminate" />
        }
      </section>
    </ng-container>
  `,
})
export class AssistantPage {
  readonly assistant = inject(AssistantService);
  private readonly history = inject(AiHistoryService);
  private readonly household = inject(HouseholdContextService);
  private readonly dialog = inject(MatDialog);
  private readonly currencies = inject(CurrenciesService);
  private readonly transloco = inject(TranslocoService);

  readonly settings = this.assistant.settings;
  readonly canWrite = this.household.canWrite;
  readonly providers = PROVIDERS;
  readonly providerIds = Object.keys(PROVIDERS) as AiProvider[];
  readonly disclaimer = DISCLAIMER;
  readonly suggestions = SUGGESTIONS;

  readonly tab = signal<Tab>('chat');
  readonly file = signal<PreparedFile | null>(null);
  readonly fileError = signal(false);
  readonly conversations = signal<ConversationInfo[] | null>(null);
  readonly historyError = signal(false);
  readonly provider = signal<AiProvider>('claude');
  readonly models = signal<{ id: string; name: string }[]>([]);
  readonly settingsMessage = signal<string | null>(null);
  question = '';
  key = '';
  modelName = '';
  zeroRetention = true;
  agreed = false;

  readonly asked = computed(() => this.assistant.messages().filter((m) => m.mine).length);
  readonly spent = computed(() => this.assistant.messages().reduce((s, m) => ({ input: s.input + (m.tokens?.input ?? 0), output: s.output + (m.tokens?.output ?? 0) }), { input: 0, output: 0 }));
  readonly totals = computed(() => ({ input: this.total('input'), output: this.total('output'), cached: this.total('cached') }));

  isReady = ready;
  money = (amount: string, currency: string) => formatMoney(amount, this.currencies.get(currency));
  isAccepted = accepted;
  model = (s: AiSettings) => modelOf(s);
  providerLabel = (s: AiSettings) => PROVIDERS[s.provider].label;
  sum = (e: AiUsageEntry, key: 'input' | 'output' | 'cached') => e.rounds.reduce((s, r) => s + r[key], 0);
  private total = (key: 'input' | 'output' | 'cached') => this.assistant.usage().reduce((s, e) => s + this.sum(e, key), 0);

  constructor() {
    // Sin configuración en memoria (al entrar, o tras cambiar de hogar): se vuelve a leer.
    effect(() => {
      if (this.settings() !== null) return;
      untracked(() => {
        this.tab.set('chat');
        this.conversations.set(null);
        this.file.set(null);
        void this.assistant.load();
      });
    });
  }

  show(tab: Tab) {
    this.tab.set(tab);
    const s = this.settings();
    if (tab === 'settings' && s) {
      this.pickProvider(s.provider, s);
      this.zeroRetention = s.zeroRetention;
      this.settingsMessage.set(null);
    }
    if (tab === 'history') void this.loadHistory();
  }

  onEnter(event: Event) {
    if ((event as KeyboardEvent).shiftKey) return;
    event.preventDefault();
    void this.send();
  }

  async send(suggestion?: string) {
    const s = this.settings();
    const question = suggestion ?? this.question;
    const file = this.file();
    if (this.assistant.busy() || !s || !ready(s) || (!question.trim() && !file)) return;
    this.question = '';
    this.file.set(null);
    this.fileError.set(false);
    await this.assistant.send(question, file);
  }

  async attach(picker: HTMLInputElement) {
    const chosen = picker.files?.[0];
    picker.value = '';
    if (!chosen) return;
    this.fileError.set(false);
    try {
      const prepared = await prepareFile(chosen);
      if (!prepared.mime.startsWith('image/')) throw new AttachmentError('type');
      this.file.set(prepared);
    } catch {
      this.fileError.set(true);
    }
  }

  private async loadHistory() {
    this.historyError.set(false);
    this.conversations.set(null);
    try {
      this.conversations.set(await this.history.list());
    } catch {
      this.historyError.set(true);
    }
  }

  async resume(c: ConversationInfo) {
    try {
      await this.assistant.open(c.id);
      this.tab.set('chat');
    } catch {
      this.historyError.set(true);
    }
  }

  private confirm(key: 'delete' | 'deleteAll', message: string) {
    const t = (k: string) => this.transloco.translate(`asistente.${k}`);
    return confirmDialog(this.dialog, { title: t(`confirm.${key}`), message, confirm: t('delete'), cancel: t('draft.cancel') });
  }

  async remove(c: ConversationInfo) {
    if (!(await this.confirm('delete', c.title))) return;
    try {
      await this.history.remove(c.id);
      this.assistant.forget(c.id);
      this.conversations.update((l) => l?.filter((x) => x.id !== c.id) ?? null);
    } catch {
      this.historyError.set(true);
    }
  }

  async removeAll() {
    if (!(await this.confirm('deleteAll', this.transloco.translate('asistente.confirm.deleteAllBody')))) return;
    try {
      await this.history.clear();
      this.assistant.forget();
      this.conversations.set([]);
    } catch {
      this.historyError.set(true);
    }
  }

  clearUsage() {
    void this.assistant.clearUsage();
  }

  accept(s: AiSettings) {
    return this.assistant.saveSettings({ ...s, consentVersion: AI_CONSENT_VERSION, consentAt: todayIso() }).then(() => this.show('settings'));
  }

  pickProvider(provider: AiProvider, s: AiSettings) {
    this.provider.set(provider);
    this.key = '';
    this.modelName = modelOf(s, provider);
    this.models.set([]);
  }

  async loadModels(s: AiSettings) {
    const p = this.provider();
    const key = this.key.trim() || s.keys[p] || '';
    if (p === 'claude' && !key) return this.settingsMessage.set(this.transloco.translate('asistente.errors.keyFirst'));
    try {
      this.models.set(await listModels(p, key));
      this.settingsMessage.set(this.transloco.translate('asistente.modelsLoaded', { n: this.models().length }));
    } catch (e) {
      this.settingsMessage.set(e instanceof AiError ? e.message : this.transloco.translate('asistente.errors.models'));
    }
  }

  async saveSettings(s: AiSettings) {
    const p = this.provider();
    const key = this.key.trim() || s.keys[p] || '';
    const model = this.modelName.trim();
    if (!key) return this.settingsMessage.set(this.transloco.translate('asistente.errors.key'));
    if (!model) return this.settingsMessage.set(this.transloco.translate('asistente.errors.model'));
    await this.assistant.saveSettings({ ...s, provider: p, keys: { ...s.keys, [p]: key }, models: { ...s.models, [p]: model }, zeroRetention: this.zeroRetention });
    this.key = '';
    this.settingsMessage.set(this.transloco.translate('asistente.settingsSaved'));
  }

  allowBusiness(s: AiSettings, business: boolean) {
    void this.assistant.saveSettings({ ...s, business });
  }

  async disable() {
    await this.assistant.disable();
    this.agreed = false;
    const s = this.settings();
    if (s) this.pickProvider(s.provider, s);
    this.settingsMessage.set(null);
  }
}

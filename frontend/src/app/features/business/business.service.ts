import { HttpClient } from '@angular/common/http';
import { Injectable, computed, effect, inject, signal, untracked } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { v7 as uuidv7 } from 'uuid';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { DOC_PALETTE_NAMES, DOC_TEMPLATES } from './business.model';
import type {
  BusinessDocument,
  Client,
  ClientDto,
  DocPayload,
  DocStatus,
  DocumentDraft,
  DocumentDto,
  Issuer,
  IssuerPayload,
  PartyPayload,
} from './business.model';

interface Overview {
  entitled: boolean;
  clients: ClientDto[];
  documents: DocumentDto[];
}

/**
 * Negocio (plan Emprendedor): clientes, cotizaciones y documentos de cobro, cifrados con la clave del hogar.
 * No son facturas fiscales. "Activado" = la persona ya creó el perfil de su negocio.
 */
@Injectable({ providedIn: 'root' })
export class BusinessService {
  private readonly http = inject(HttpClient);
  private readonly household = inject(HouseholdContextService);

  private readonly clientsState = signal<Client[]>([]);
  private readonly issuerState = signal<Issuer | null>(null);
  private readonly docsState = signal<BusinessDocument[]>([]);
  private readonly entitledState = signal(false);
  private readonly loadedState = signal(false);

  readonly clients = this.clientsState.asReadonly();
  readonly issuer = this.issuerState.asReadonly();
  readonly documents = this.docsState.asReadonly();
  /** Tiene el plan Emprendedor vigente. Sin él, el negocio se ve pero no se cambia. */
  readonly entitled = this.entitledState.asReadonly();
  readonly loaded = this.loadedState.asReadonly();
  readonly enabled = computed(() => this.issuerState() !== null);

  constructor() {
    const vault = inject(KeyVaultService);
    effect(() => {
      // Al bloquear o cambiar de hogar, nada descifrado queda en memoria.
      vault.generation();
      untracked(() => this.reset());
    });
  }

  private base() {
    return `/api/households/${this.household.requireHousehold().id}/business`;
  }

  private reset() {
    this.clientsState.set([]);
    this.issuerState.set(null);
    this.docsState.set([]);
    this.entitledState.set(false);
    this.loadedState.set(false);
  }

  async ensureLoaded() {
    if (!this.loadedState()) await this.load();
  }

  async load() {
    const o = await firstValueFrom(this.http.get<Overview>(this.base()));
    const parties = await Promise.all(o.clients.map(async (dto) => ({ dto, p: await this.household.open<PartyPayload & Partial<IssuerPayload>>('business_clients', dto.id, dto.payload, dto.keyVersion) })));
    const issuer = parties.find((x) => x.dto.isIssuer);
    this.issuerState.set(issuer ? { ...withIssuerDefaults(issuer.p), id: issuer.dto.id, revision: issuer.dto.revision } : null);
    this.clientsState.set(parties.filter((x) => !x.dto.isIssuer).map((x) => ({ ...x.p, id: x.dto.id, revision: x.dto.revision })));
    this.docsState.set(await Promise.all(o.documents.map((d) => this.decryptDoc(d))));
    this.entitledState.set(o.entitled);
    this.loadedState.set(true);
  }

  // ── Perfil del negocio ──
  async saveIssuer(p: IssuerPayload) {
    const current = this.issuerState();
    if (current) {
      const dto = await firstValueFrom(this.http.put<ClientDto>(`${this.base()}/clients/${current.id}`, { expectedRevision: current.revision, ...(await this.household.seal('business_clients', current.id, p)) }));
      this.issuerState.set({ ...p, id: dto.id, revision: dto.revision });
      return;
    }
    const id = uuidv7();
    const dto = await firstValueFrom(this.http.post<ClientDto>(`${this.base()}/clients`, { id, isIssuer: true, ...(await this.household.seal('business_clients', id, p)) }));
    this.issuerState.set({ ...p, id: dto.id, revision: dto.revision });
  }

  // ── Clientes ──
  async saveClient(existing: Client | null, p: PartyPayload): Promise<Client> {
    if (existing) {
      const dto = await firstValueFrom(this.http.put<ClientDto>(`${this.base()}/clients/${existing.id}`, { expectedRevision: existing.revision, ...(await this.household.seal('business_clients', existing.id, p)) }));
      const c = { ...p, id: dto.id, revision: dto.revision };
      this.clientsState.update((l) => l.map((x) => (x.id === c.id ? c : x)));
      return c;
    }
    const id = uuidv7();
    const dto = await firstValueFrom(this.http.post<ClientDto>(`${this.base()}/clients`, { id, ...(await this.household.seal('business_clients', id, p)) }));
    const c = { ...p, id: dto.id, revision: dto.revision };
    this.clientsState.update((l) => [...l, c]);
    return c;
  }

  async removeClient(c: Client) {
    await firstValueFrom(this.http.delete(`${this.base()}/clients/${c.id}`, { params: { expectedRevision: c.revision } }));
    this.clientsState.update((l) => l.filter((x) => x.id !== c.id));
  }

  // ── Documentos ──
  async createDocument(d: DocumentDraft): Promise<BusinessDocument> {
    const id = uuidv7();
    const { kind, clientId, issueDate, dueDate, currency, ...payload } = d;
    const dto = await firstValueFrom(this.http.post<DocumentDto>(`${this.base()}/documents`, { id, kind, clientId, issueDate, dueDate, currency, ...(await this.household.seal('business_documents', id, payload satisfies DocPayload)) }));
    const doc = await this.decryptDoc(dto);
    this.docsState.update((l) => [...l, doc]);
    return doc;
  }

  async updateDocument(existing: BusinessDocument, d: DocumentDraft): Promise<BusinessDocument> {
    const { kind: _k, clientId, issueDate, dueDate, currency, ...payload } = d;
    const dto = await firstValueFrom(
      this.http.put<DocumentDto>(`${this.base()}/documents/${existing.id}`, { expectedRevision: existing.revision, clientId, issueDate, dueDate, currency, ...(await this.household.seal('business_documents', existing.id, payload satisfies DocPayload)) }),
    );
    return this.replace(await this.decryptDoc(dto));
  }

  /** Cambia el estado. Al emitir, el servidor asigna el número consecutivo. `changes` actualiza el contenido (p. ej. al cobrar). */
  async setStatus(doc: BusinessDocument, status: Exclude<DocStatus, 'DRAFT'>, changes?: Partial<DocPayload>): Promise<BusinessDocument> {
    const body: Record<string, unknown> = { expectedRevision: doc.revision, status };
    if (changes) {
      const { id: _i, clientId: _c, kind: _k, status: _s, number: _n, issueDate: _is, dueDate: _d, currency: _cu, revision: _r, ...current } = doc;
      Object.assign(body, await this.household.seal('business_documents', doc.id, { ...current, ...changes } satisfies DocPayload));
    }
    const dto = await firstValueFrom(this.http.post<DocumentDto>(`${this.base()}/documents/${doc.id}/status`, body));
    return this.replace(await this.decryptDoc(dto));
  }

  async removeDraft(doc: BusinessDocument) {
    await firstValueFrom(this.http.delete(`${this.base()}/documents/${doc.id}`, { params: { expectedRevision: doc.revision } }));
    this.docsState.update((l) => l.filter((x) => x.id !== doc.id));
  }

  private replace(doc: BusinessDocument) {
    this.docsState.update((l) => l.map((x) => (x.id === doc.id ? doc : x)));
    return doc;
  }

  private async decryptDoc(dto: DocumentDto): Promise<BusinessDocument> {
    const p = await this.household.open<DocPayload>('business_documents', dto.id, dto.payload, dto.keyVersion);
    const { payload: _p, keyVersion: _k, ...meta } = dto;
    return { ...meta, ...p };
  }
}

const withIssuerDefaults = (p: PartyPayload & Partial<IssuerPayload>): IssuerPayload => ({ ...p, defaultTaxPct: p.defaultTaxPct ?? '7', defaultTerms: p.defaultTerms ?? '', template: DOC_TEMPLATES.find((t) => t === p.template) ?? 'classic', palette: DOC_PALETTE_NAMES.find((c) => c === p.palette) ?? 'black' });

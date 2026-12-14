import { HttpClient } from '@angular/common/http';
import { Injectable, computed, effect, inject, signal, untracked } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { v7 as uuidv7 } from 'uuid';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { safeType, type PreparedFile } from './attachment-files';

/** A qué pertenece: un movimiento (salario, pago de deuda…) o una deuda. */
export type AttachmentOwner = { transactionId: string } | { debtId: string };

interface AttachmentPayload {
  name: string;
  mime: string;
  size: number;
}

export interface Attachment extends AttachmentPayload {
  id: string;
  ownerId: string;
  keyVersion: number;
}

interface AttachmentDto {
  id: string;
  transactionId: string | null;
  debtId: string | null;
  payload: string;
  keyVersion: number;
}

export const ownerId = (owner: AttachmentOwner) => ('debtId' in owner ? owner.debtId : owner.transactionId);

/** Comprobantes del hogar. El nombre y el archivo se cifran acá: el servidor no los puede leer. */
@Injectable({ providedIn: 'root' })
export class AttachmentsService {
  private readonly http = inject(HttpClient);
  private readonly household = inject(HouseholdContextService);
  private readonly state = signal<Attachment[]>([]);

  private readonly byOwner = computed(() => {
    const groups = new Map<string, Attachment[]>();
    for (const a of this.state()) groups.set(a.ownerId, [...(groups.get(a.ownerId) ?? []), a]);
    return groups;
  });

  constructor() {
    const vault = inject(KeyVaultService);
    effect(() => {
      // Al bloquear o cambiar de hogar, los datos descifrados no quedan en memoria.
      vault.generation();
      untracked(() => this.state.set([]));
    });
  }

  private base() {
    return `/api/households/${this.household.requireHousehold().id}/attachments`;
  }

  of(owner: AttachmentOwner | string): Attachment[] {
    return this.byOwner().get(typeof owner === 'string' ? owner : ownerId(owner)) ?? [];
  }

  async load() {
    const { items } = await firstValueFrom(this.http.get<{ items: AttachmentDto[] }>(this.base()));
    this.state.set(await Promise.all(items.map((dto) => this.decrypt(dto))));
  }

  async add(owner: AttachmentOwner, file: PreparedFile) {
    const id = uuidv7();
    const meta: AttachmentPayload = { name: file.name, mime: file.mime, size: file.bytes.length };
    const { payload, keyVersion } = await this.household.seal('attachments', id, meta);
    const content = await this.household.sealBytes('attachment_files', id, file.bytes, keyVersion);
    const form = new FormData();
    for (const [key, value] of Object.entries({ id, ...owner, payload, keyVersion })) form.append(key, String(value));
    form.append('file', new Blob([content as Uint8Array<ArrayBuffer>]), id);
    const dto = await firstValueFrom(this.http.post<AttachmentDto>(this.base(), form));
    const added = await this.decrypt(dto);
    this.state.update((list) => [...list, added]);
  }

  /** Descarga y descifra el archivo. */
  async open(attachment: Attachment): Promise<Blob> {
    const data = await firstValueFrom(this.http.get(`${this.base()}/${attachment.id}/content`, { responseType: 'arraybuffer' }));
    const bytes = await this.household.openBytes('attachment_files', attachment.id, new Uint8Array(data), attachment.keyVersion);
    return new Blob([bytes as Uint8Array<ArrayBuffer>], { type: safeType(attachment.mime) });
  }

  async remove(attachment: Attachment) {
    await firstValueFrom(this.http.delete(`${this.base()}/${attachment.id}`));
    this.state.update((list) => list.filter((a) => a.id !== attachment.id));
  }

  private async decrypt(dto: AttachmentDto): Promise<Attachment> {
    const meta = await this.household.open<AttachmentPayload>('attachments', dto.id, dto.payload, dto.keyVersion);
    return { ...meta, id: dto.id, ownerId: (dto.transactionId ?? dto.debtId)!, keyVersion: dto.keyVersion };
  }
}

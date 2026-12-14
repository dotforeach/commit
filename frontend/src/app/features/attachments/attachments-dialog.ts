import { Component, computed, inject, signal, type OnDestroy } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialog, MatDialogModule } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { confirmDialog } from '../../shared/confirm-dialog/confirm-dialog';
import { ACCEPTED_TYPES, AttachmentError, prepareFile } from './attachment-files';
import { AttachmentsService, type Attachment, type AttachmentOwner } from './attachments.service';

export interface AttachmentsDialogData {
  owner: AttachmentOwner;
  title: string;
}

/** Los comprobantes de un movimiento o de una deuda: ver, descargar, agregar y quitar. */
@Component({
  selector: 'app-attachments-dialog',
  imports: [TranslocoDirective, MatButtonModule, MatDialogModule, MatIconModule, MatProgressBarModule],
  templateUrl: './attachments-dialog.html',
  styleUrl: './attachments-dialog.scss',
})
export class AttachmentsDialog implements OnDestroy {
  private readonly attachments = inject(AttachmentsService);
  private readonly dialog = inject(MatDialog);
  private readonly transloco = inject(TranslocoService);
  readonly household = inject(HouseholdContextService);
  readonly data = inject<AttachmentsDialogData>(MAT_DIALOG_DATA);

  readonly accept = ACCEPTED_TYPES.join(',');
  readonly items = computed(() => this.attachments.of(this.data.owner));
  readonly busy = signal(false);
  /** Claves de traducción de lo que falló (puede fallar más de un archivo). */
  readonly errors = signal<{ key: string; name?: string }[]>([]);
  readonly preview = signal<{ id: string; name: string; url: string; image: boolean } | null>(null);

  constructor() {
    void this.run(() => this.attachments.load(), 'load');
  }

  ngOnDestroy() {
    this.closePreview();
  }

  async add(input: HTMLInputElement) {
    const files = Array.from(input.files ?? []);
    input.value = '';
    this.errors.set([]);
    this.busy.set(true);
    for (const file of files) {
      try {
        await this.attachments.add(this.data.owner, await prepareFile(file));
      } catch (error) {
        const key = error instanceof AttachmentError ? error.reason : 'save';
        this.errors.update((list) => [...list, { key, name: file.name }]);
      }
    }
    this.busy.set(false);
  }

  async show(attachment: Attachment) {
    await this.run(async () => {
      const blob = await this.attachments.open(attachment);
      this.closePreview();
      this.preview.set({ id: attachment.id, name: attachment.name, url: URL.createObjectURL(blob), image: blob.type.startsWith('image/') });
    }, 'open');
  }

  async remove(attachment: Attachment) {
    const t = (key: string, params?: object) => this.transloco.translate(`attachments.delete.${key}`, params);
    const ok = await confirmDialog(this.dialog, {
      title: t('title'),
      message: t('message', { name: attachment.name }),
      confirm: t('confirm'),
      cancel: t('cancel'),
      destructive: true,
    });
    if (!ok) return;
    if (this.preview()?.id === attachment.id) this.closePreview();
    await this.run(() => this.attachments.remove(attachment), 'save');
  }

  kilobytes(size: number) {
    return size >= 1024 * 1024 ? `${(size / 1024 / 1024).toFixed(1)} MB` : `${Math.max(1, Math.round(size / 1024))} KB`;
  }

  private closePreview() {
    const open = this.preview();
    if (open) URL.revokeObjectURL(open.url);
    this.preview.set(null);
  }

  private async run(fn: () => Promise<unknown>, error: string) {
    this.errors.set([]);
    this.busy.set(true);
    try {
      await fn();
    } catch {
      this.errors.set([{ key: error }]);
    } finally {
      this.busy.set(false);
    }
  }
}

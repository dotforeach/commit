export type DocKind = 'QUOTE' | 'INVOICE';
export type DocStatus = 'DRAFT' | 'SENT' | 'ACCEPTED' | 'REJECTED' | 'PAID' | 'VOID';

/** Contacto (cliente) o el perfil del propio negocio. Todo va cifrado en el payload. */
export interface PartyPayload {
  name: string;
  taxId: string;
  email: string;
  phone: string;
  address: string;
  notes: string;
}

/** Perfil del negocio: además de sus datos, lo que se repite en cada documento. */
export interface IssuerPayload extends PartyPayload {
  /** ITBMS u otro impuesto por defecto, en % ("7"). */
  defaultTaxPct: string;
  /** Condiciones y forma de pago que salen al pie. */
  defaultTerms: string;
}

export interface DocItem {
  description: string;
  quantity: string;
  unitPrice: string;
  /** % de descuento ("10"). */
  discountPct: string;
  /** % de impuesto ("7"). */
  taxPct: string;
}

/** Lo cifrado de un documento. Copia los datos de quien emite y de quien recibe: cambiar un cliente no altera lo ya emitido. */
export interface DocPayload {
  issuer: Pick<PartyPayload, 'name' | 'taxId' | 'email' | 'phone' | 'address'>;
  client: Pick<PartyPayload, 'name' | 'taxId' | 'email' | 'phone' | 'address'>;
  items: DocItem[];
  notes: string;
  terms: string;
  paidAt: string | null;
  /** Movimiento de ingreso creado al cobrar. */
  transactionId: string | null;
}

export interface ClientDto {
  id: string;
  isIssuer: boolean;
  payload: string;
  keyVersion: number;
  revision: string;
}
export interface DocumentDto {
  id: string;
  clientId: string | null;
  kind: DocKind;
  status: DocStatus;
  number: number | null;
  issueDate: string;
  dueDate: string | null;
  currency: string;
  payload: string;
  keyVersion: number;
  revision: string;
}

export interface Client extends PartyPayload {
  id: string;
  revision: string;
}
export interface Issuer extends IssuerPayload {
  id: string;
  revision: string;
}
export interface BusinessDocument extends DocPayload {
  id: string;
  clientId: string | null;
  kind: DocKind;
  status: DocStatus;
  number: number | null;
  issueDate: string;
  dueDate: string | null;
  currency: string;
  revision: string;
}

/** Lo que la persona edita de un documento. */
export interface DocumentDraft extends DocPayload {
  clientId: string | null;
  kind: DocKind;
  issueDate: string;
  dueDate: string | null;
  currency: string;
}

export const emptyParty = (): PartyPayload => ({ name: '', taxId: '', email: '', phone: '', address: '', notes: '' });
export const emptyItem = (taxPct = '0'): DocItem => ({ description: '', quantity: '1', unitPrice: '', discountPct: '0', taxPct });

/** Etiqueta del documento: "Cotización 0003", "Factura 0012" o "Borrador" (aún sin número). */
export function docNumber(n: number | null): string {
  return n === null ? '' : String(n).padStart(4, '0');
}

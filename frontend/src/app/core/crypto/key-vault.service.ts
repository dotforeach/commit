import { Injectable, computed, signal } from '@angular/core';
import { forgetIdentity, persistIdentity, restoreIdentity } from './session-keys';
import type { MeResponse } from '../api/api.types';
import { openPrivateKeys, sealPrivateKeys, wipeIdentity, type Identity } from './identity';
import { DEFAULT_KDF_PARAMS, deriveKeyFromPassphrase, randomSalt } from './kdf';
import { signKeyUpdate, type KeyUpdateFields } from './key-update';
import { keyFingerprint } from './fingerprint';
import { recoveryKeyFromPhrase } from './recovery-phrase';
import { generateHouseholdKey, unwrapHouseholdKey, unwrapHouseholdKeyPq, wrapHouseholdKey, wrapHouseholdKeyPq } from './member-key';
import { openDirectKey, wrapDirectKey } from './direct-key';
import { generatePqKeys, openPqSeed, pqOpen, sealPqSeed, signPqPublicKey, verifyPqPublicKey, type PqKeys } from './pq';
import { fromBase64, getSodium, toBase64 } from './sodium';

export class WrongPassphraseError extends Error {
  constructor() {
    super('Clave de descifrado incorrecta');
  }
}

export class WrongRecoveryPhraseError extends Error {
  constructor() {
    super('Frase de recuperación incorrecta');
  }
}

/** Cuerpo de PUT /api/me/keys: la clave de descifrado, la frase de recuperación y/o la clave poscuántica. */
export interface UpdateKeysRequest {
  keyVersion: number;
  passphrase?: { encryptedPrivateKeys: string; kdfSalt: string; kdfParams: typeof DEFAULT_KDF_PARAMS };
  recovery?: { recoveryEncryptedKeys: string; recoveryKdfSalt: string };
  pqPublicKey?: string;
  pqPublicKeySignature?: string;
  pqEncryptedSeed?: string;
  pqRecoveryEncryptedSeed?: string;
  signature: string;
}

/** Un envoltorio de la clave de un hogar, en uno o los dos formatos (base64). */
export interface WrapBody {
  wrappedKey?: string;
  signature?: string;
  wrappedKeyPq?: string;
  signaturePq?: string;
}

/** Lo que hace falta para envolverle una clave a otra persona (de GET …/members). */
export interface WrapRecipient {
  userId: string;
  publicKey: Uint8Array;
  signingPublicKey: Uint8Array;
  userKeyVersion: number;
  pqPublicKey: Uint8Array | null;
  pqPublicKeySignature: Uint8Array | null;
  pqComplete: boolean;
}

/** Un miembro tal como lo devuelve GET /api/households/:id/members (campos de claves). */
export interface MemberKeysDto {
  userId: string;
  status: 'PENDING_KEY' | 'ACTIVE';
  publicKey: string | null;
  signingPublicKey: string | null;
  userKeyVersion: number | null;
  pqPublicKey: string | null;
  pqPublicKeySignature: string | null;
  pqComplete: boolean;
}

/** Lo que la bóveda necesita para envolverle la clave del hogar a un miembro. */
export async function recipientFromMember(m: MemberKeysDto): Promise<WrapRecipient> {
  if (!m.publicKey || !m.signingPublicKey) throw new Error('El miembro no tiene claves');
  return {
    userId: m.userId,
    publicKey: await fromBase64(m.publicKey),
    signingPublicKey: await fromBase64(m.signingPublicKey),
    userKeyVersion: m.userKeyVersion ?? 1,
    pqPublicKey: m.pqPublicKey ? await fromBase64(m.pqPublicKey) : null,
    pqPublicKeySignature: m.pqPublicKeySignature ? await fromBase64(m.pqPublicKeySignature) : null,
    pqComplete: m.pqComplete,
  };
}

/** Su clave X-Wing solo se usa si la firmó su Ed25519 (la de la huella verificada). */
export class UnverifiedPqKeyError extends Error {
  constructor() {
    super('La clave poscuántica de esa persona no está firmada por ella');
  }
}

/**
 * Bóveda de claves en memoria. Nada de esto se guarda en localStorage, IndexedDB ni cookies:
 * al recargar, bloquear o cerrar sesión, hay que volver a ingresar la clave de descifrado.
 */
@Injectable({ providedIn: 'root' })
export class KeyVaultService {
  private readonly identity = signal<Identity | null>(null);
  /** householdId → versión → clave */
  private householdKeys = new Map<string, Map<number, Uint8Array>>();
  /** Alta de la clave poscuántica armada al desbloquear (hace falta la clave de descifrado); la envía PqMigrationService. */
  private pendingEnrollment: UpdateKeysRequest | null = null;

  readonly isUnlocked = computed(() => this.identity() !== null);
  /** Sube al bloquear o al cambiar de hogar: los servicios descartan los datos descifrados. */
  private readonly gen = signal(0);
  readonly generation = this.gen.asReadonly();

  /** Descarta los datos descifrados en memoria (p. ej. al cambiar de hogar), sin bloquear. */
  resetData() {
    this.gen.update((g) => g + 1);
  }

  async unlockWithPassphrase(me: MeResponse, passphrase: string): Promise<void> {
    const identity = await this.openWithPassphrase(me, passphrase, true);
    await this.unlockWithIdentity(me, identity);
  }

  /**
   * Abre las claves privadas (y la semilla X-Wing, si ya migró) con la clave de descifrado, sin
   * desbloquear la bóveda. Con `enroll`, a quien todavía no tiene clave poscuántica se le genera
   * una y se deja armado el pedido para publicarla (sellada con esta misma clave de descifrado).
   */
  async openWithPassphrase(me: MeResponse, passphrase: string, enroll = false): Promise<Identity> {
    const kek = await deriveKeyFromPassphrase(passphrase, await fromBase64(me.keys.kdfSalt), me.keys.kdfParams);
    try {
      let identity: Identity;
      try {
        identity = await openPrivateKeys(await fromBase64(me.keys.encryptedPrivateKeys), kek, 'passphrase', await this.expectedPublicKeys(me));
      } catch {
        throw new WrongPassphraseError();
      }
      if (me.keys.pqEncryptedSeed && me.keys.pqPublicKey) {
        identity.pq = await openPqSeed(await fromBase64(me.keys.pqEncryptedSeed), kek, 'passphrase', await this.verifiedOwnPqKey(me, identity));
      } else if (enroll) {
        identity.pq = await generatePqKeys();
        this.pendingEnrollment = await this.signedUpdate(me, identity, {
          ...(await this.pqPublication(me, identity, identity.pq)),
          pqEncryptedSeed: await sealPqSeed(identity.pq.seed, kek, 'passphrase'),
        });
      }
      return identity;
    } finally {
      (await getSodium()).memzero(kek);
    }
  }

  /** Abre las claves privadas (y la semilla X-Wing, si ya está sellada con la frase) con la frase de recuperación. */
  async openWithRecoveryPhrase(me: MeResponse, phrase: string[]): Promise<Identity> {
    const rk = await recoveryKeyFromPhrase(phrase, await fromBase64(me.keys.recoveryKdfSalt));
    try {
      let identity: Identity;
      try {
        identity = await openPrivateKeys(await fromBase64(me.keys.recoveryEncryptedKeys), rk, 'recovery', await this.expectedPublicKeys(me));
      } catch {
        throw new WrongRecoveryPhraseError();
      }
      if (me.keys.pqRecoveryEncryptedSeed && me.keys.pqPublicKey) {
        identity.pq = await openPqSeed(await fromBase64(me.keys.pqRecoveryEncryptedSeed), rk, 'recovery', await this.verifiedOwnPqKey(me, identity));
      }
      return identity;
    } finally {
      (await getSodium()).memzero(rk);
    }
  }

  /** Pedido pendiente para publicar la clave poscuántica (una sola vez). */
  takePendingEnrollment(): UpdateKeysRequest | null {
    const r = this.pendingEnrollment;
    this.pendingEnrollment = null;
    return r;
  }

  /** La clave X-Wing de la bóveda coincide con la publicada en el servidor. */
  async hasPublishedPq(me: MeResponse): Promise<boolean> {
    const pq = this.identity()?.pq;
    if (!pq || !me.keys.pqPublicKey) return false;
    return (await getSodium()).memcmp(pq.publicKey, await fromBase64(me.keys.pqPublicKey));
  }

  /**
   * Sella la semilla X-Wing también con la frase (completa la migración). Verifica primero que la
   * frase abra las claves privadas: así no se sella con una frase equivocada.
   */
  async buildPqRecoverySeal(me: MeResponse, phrase: string[]): Promise<UpdateKeysRequest> {
    const identity = this.requireIdentity();
    if (!identity.pq) throw new Error('Todavía no hay clave poscuántica');
    const salt = await fromBase64(me.keys.recoveryKdfSalt);
    const rk = await recoveryKeyFromPhrase(phrase, salt);
    try {
      try {
        await openPrivateKeys(await fromBase64(me.keys.recoveryEncryptedKeys), rk, 'recovery', await this.expectedPublicKeys(me));
      } catch {
        throw new WrongRecoveryPhraseError();
      }
      return this.signedUpdate(me, identity, { pqRecoveryEncryptedSeed: await sealPqSeed(identity.pq.seed, rk, 'recovery') });
    } finally {
      (await getSodium()).memzero(rk);
    }
  }

  /**
   * Migración: vuelve a envolver, para mí, las claves de hogar que todavía no tienen el formato
   * poscuántico. Mientras la frase no selle la semilla, también el clásico (si recupero con la
   * frase, solo tendría X25519).
   */
  async ownRewraps(me: MeResponse): Promise<({ householdId: string; version: number } & WrapBody)[]> {
    const identity = this.requireIdentity();
    if (!identity.pq || !(await this.hasPublishedPq(me))) return [];
    const complete = !!me.keys.pqRecoveryEncryptedSeed;
    const items: ({ householdId: string; version: number } & WrapBody)[] = [];
    for (const h of me.households) {
      if (h.status !== 'ACTIVE') continue;
      for (const mk of h.memberKeys) {
        if (mk.wrappedKeyPq && (complete || mk.wrappedKey)) continue;
        const householdKey = this.householdKeys.get(h.id)?.get(mk.version);
        if (!householdKey) continue;
        items.push({
          householdId: h.id,
          version: mk.version,
          ...(await this.wrapFor(h.id, mk.version, householdKey, {
            userId: me.user.id,
            publicKey: identity.boxPublicKey,
            pqPublicKey: identity.pq.publicKey,
            pqComplete: complete,
          })),
        });
      }
    }
    return items;
  }

  async unlockWithIdentity(me: MeResponse, identity: Identity): Promise<void> {
    await this.loadHouseholdKeys(me, identity);
    this.identity.set(identity);
    await persistIdentity(identity);
  }

  /** Sella algo para mí (solo mi clave privada lo abre), p. ej. el progreso de Aprende que se guarda en el servidor. */
  async sealForMe(data: Uint8Array): Promise<Uint8Array> {
    const identity = this.requireIdentity();
    return (await getSodium()).crypto_box_seal(data, identity.boxPublicKey);
  }

  /** Cifra para otra persona con crypto_box (mi clave privada + su clave pública): solo ella y yo lo abrimos. */
  async boxFor(peerPublicKey: Uint8Array, plaintext: Uint8Array): Promise<Uint8Array> {
    const identity = this.requireIdentity();
    const s = await getSodium();
    const nonce = s.randombytes_buf(s.crypto_box_NONCEBYTES);
    const cipher = s.crypto_box_easy(plaintext, nonce, peerPublicKey, identity.boxSecretKey);
    const out = new Uint8Array(nonce.length + cipher.length);
    out.set(nonce);
    out.set(cipher, nonce.length);
    return out;
  }

  /** Abre algo cifrado con boxFor entre esta persona y yo (sirve tanto si lo envié como si lo recibí). */
  async boxOpen(peerPublicKey: Uint8Array, blob: Uint8Array): Promise<Uint8Array> {
    const identity = this.requireIdentity();
    const s = await getSodium();
    const n = s.crypto_box_NONCEBYTES;
    return s.crypto_box_open_easy(blob.subarray(n), blob.subarray(0, n), peerPublicKey, identity.boxSecretKey);
  }

  /**
   * Abre algo sellado para mí: con X-Wing (si se selló con mi clave poscuántica, con ese AAD) o con
   * crypto_box_seal. El primer byte no alcanza para distinguirlos (el sealed box empieza con una
   * clave efímera al azar): se prueba X-Wing y, si su autenticación falla, el formato clásico.
   */
  async openSealed(sealed: Uint8Array, pqAad?: string): Promise<Uint8Array> {
    const identity = this.requireIdentity();
    if (identity.pq && pqAad && sealed[0] === 0x02) {
      try {
        return await pqOpen(sealed, identity.pq.seed, pqAad);
      } catch {
        // no era X-Wing: sigue con el formato clásico
      }
    }
    return (await getSodium()).crypto_box_seal_open(sealed, identity.boxPublicKey, identity.boxSecretKey);
  }

  /** Puedo usar claves de conversación X-Wing: tengo mi clave poscuántica publicada. */
  async canUseDirectKeys(me: MeResponse): Promise<boolean> {
    return this.hasPublishedPq(me);
  }

  /**
   * Crea la clave de una conversación privada y la envuelve para mí y para la otra persona (con
   * su clave X-Wing, verificada con su Ed25519). Devuelve la clave y el cuerpo del alta.
   */
  async newDirectKey(householdId: string, myId: string, peer: WrapRecipient) {
    const identity = this.requireIdentity();
    if (!identity.pq) throw new Error('Sin clave poscuántica');
    const r = await this.checkedRecipient(peer);
    if (!r.pqPublicKey) throw new Error('Esa persona todavía no tiene clave poscuántica');
    const key = (await getSodium()).randombytes_buf(32);
    const b = async (w: { wrappedKeyPq: Uint8Array; signaturePq: Uint8Array }) => ({ wrappedKeyPq: await toBase64(w.wrappedKeyPq), signaturePq: await toBase64(w.signaturePq) });
    const mine = await wrapDirectKey({ key, householdId, userId: myId, peerId: peer.userId, recipientPqPublicKey: identity.pq.publicKey, signer: identity });
    const theirs = await wrapDirectKey({ key, householdId, userId: peer.userId, peerId: myId, recipientPqPublicKey: r.pqPublicKey, signer: identity });
    return { key, body: { mine: await b(mine), peer: await b(theirs) } };
  }

  /** Abre mi copia de la clave de una conversación (firmada por mí o por la otra persona). */
  async openDirectKey(householdId: string, myId: string, peer: { userId: string; signingPublicKey: Uint8Array }, dto: { wrappedKeyPq: string; signaturePq: string; createdById: string }) {
    const identity = this.requireIdentity();
    const signerPublicKey = dto.createdById === myId ? identity.signPublicKey : dto.createdById === peer.userId ? peer.signingPublicKey : null;
    if (!signerPublicKey) throw new Error('La clave de la conversación la creó otra persona');
    return openDirectKey({
      wrappedKeyPq: await fromBase64(dto.wrappedKeyPq),
      signaturePq: await fromBase64(dto.signaturePq),
      householdId,
      userId: myId,
      peerId: peer.userId,
      signerPublicKey,
      identity,
    });
  }

  /** Tras recargar la pestaña: reabre la bóveda con las claves guardadas en esta pestaña (si hay). */
  async tryRestore(me: MeResponse): Promise<boolean> {
    if (this.isUnlocked()) return true;
    const identity = await restoreIdentity();
    if (!identity) return false;
    try {
      await this.loadHouseholdKeys(me, identity);
      this.identity.set(identity);
      return true;
    } catch {
      await forgetIdentity();
      return false;
    }
  }

  /**
   * Arma el pedido para cifrar las claves privadas con una clave de descifrado nueva,
   * firmado con la clave privada (el servidor exige esa firma).
   */
  async buildPassphraseChange(me: MeResponse, identity: Identity, newPassphrase: string): Promise<UpdateKeysRequest> {
    const s = await getSodium();
    const kdfSalt = await randomSalt();
    const kek = await deriveKeyFromPassphrase(newPassphrase, kdfSalt, DEFAULT_KDF_PARAMS);
    try {
      const encryptedPrivateKeys = await sealPrivateKeys(identity, kek, 'passphrase');
      // La semilla X-Wing se vuelve a sellar con la clave nueva. Si no la tengo (recuperé con la
      // frase antes de completar la migración, o nunca migré), se genera una clave X-Wing nueva.
      const pq: KeyUpdateFields = {};
      if (!identity.pq) {
        identity.pq = await generatePqKeys();
        Object.assign(pq, await this.pqPublication(me, identity, identity.pq));
      }
      pq.pqEncryptedSeed = await sealPqSeed(identity.pq.seed, kek, 'passphrase');
      return this.signedUpdate(me, identity, { encryptedPrivateKeys, kdfSalt, kdfParams: DEFAULT_KDF_PARAMS, ...pq });
    } finally {
      s.memzero(kek);
    }
  }

  /**
   * Arma el pedido para reemplazar la frase de recuperación: cifra las claves privadas con la
   * clave derivada de la frase nueva (sal nueva). La frase anterior deja de abrirlas.
   */
  async buildRecoveryChange(me: MeResponse, identity: Identity, phrase: string[]): Promise<UpdateKeysRequest> {
    const s = await getSodium();
    const recoveryKdfSalt = await randomSalt();
    const rk = await recoveryKeyFromPhrase(phrase, recoveryKdfSalt);
    try {
      const recoveryEncryptedKeys = await sealPrivateKeys(identity, rk, 'recovery');
      // Con clave X-Wing, la semilla también queda sellada con la frase nueva (eso completa la migración).
      const pqRecoveryEncryptedSeed = identity.pq && me.keys.pqPublicKey ? await sealPqSeed(identity.pq.seed, rk, 'recovery') : undefined;
      return this.signedUpdate(me, identity, { recoveryEncryptedKeys, recoveryKdfSalt, ...(pqRecoveryEncryptedSeed ? { pqRecoveryEncryptedSeed } : {}) });
    } finally {
      s.memzero(rk);
    }
  }

  /** Firma un pedido de PUT /me/keys y lo pasa a base64 (passphrase/recovery anidados como espera el servidor). */
  private async signedUpdate(me: MeResponse, identity: Identity, f: KeyUpdateFields): Promise<UpdateKeysRequest> {
    const signature = await signKeyUpdate(identity, me.user.id, me.keys.keyVersion, f);
    const b = async (v: Uint8Array | undefined) => (v ? await toBase64(v) : undefined);
    const body: UpdateKeysRequest = { keyVersion: me.keys.keyVersion, signature: await toBase64(signature) };
    if (f.encryptedPrivateKeys && f.kdfSalt && f.kdfParams) {
      body.passphrase = { encryptedPrivateKeys: (await b(f.encryptedPrivateKeys))!, kdfSalt: (await b(f.kdfSalt))!, kdfParams: f.kdfParams as typeof DEFAULT_KDF_PARAMS };
    }
    if (f.recoveryEncryptedKeys && f.recoveryKdfSalt) {
      body.recovery = { recoveryEncryptedKeys: (await b(f.recoveryEncryptedKeys))!, recoveryKdfSalt: (await b(f.recoveryKdfSalt))! };
    }
    for (const k of ['pqPublicKey', 'pqPublicKeySignature', 'pqEncryptedSeed', 'pqRecoveryEncryptedSeed'] as const) {
      const v = await b(f[k]);
      if (v) body[k] = v;
    }
    return body;
  }

  /** Clave X-Wing nueva, firmada por mi Ed25519. */
  private async pqPublication(me: MeResponse, identity: Identity, pq: PqKeys) {
    return { pqPublicKey: pq.publicKey, pqPublicKeySignature: await signPqPublicKey(identity, me.user.id, me.keys.keyVersion, pq.publicKey) };
  }

  /** Mi clave X-Wing publicada, verificada con MI Ed25519 (no confío en lo que diga el servidor). */
  private async verifiedOwnPqKey(me: MeResponse, identity: Identity): Promise<Uint8Array> {
    const publicKey = await fromBase64(me.keys.pqPublicKey!);
    const ok = await verifyPqPublicKey({
      userId: me.user.id,
      keyVersion: me.keys.keyVersion,
      publicKey,
      signature: await fromBase64(me.keys.pqPublicKeySignature ?? ''),
      signPublicKey: identity.signPublicKey,
    });
    if (!ok) throw new Error('Mi clave poscuántica no está firmada por mí');
    return publicKey;
  }

  /** Envuelve una clave de hogar en el/los formato(s) que corresponden a quien la recibe. */
  private async wrapFor(
    householdId: string,
    version: number,
    householdKey: Uint8Array,
    r: { userId: string; publicKey: Uint8Array; pqPublicKey: Uint8Array | null; pqComplete: boolean },
  ): Promise<WrapBody> {
    const identity = this.requireIdentity();
    const out: WrapBody = {};
    if (!r.pqComplete) {
      const w = await wrapHouseholdKey({ householdKey, householdId, version, recipientUserId: r.userId, recipientPublicKey: r.publicKey, signer: identity });
      out.wrappedKey = await toBase64(w.wrappedKey);
      out.signature = await toBase64(w.signature);
    }
    if (r.pqPublicKey) {
      const w = await wrapHouseholdKeyPq({ householdKey, householdId, version, recipientUserId: r.userId, recipientPqPublicKey: r.pqPublicKey, signer: identity });
      out.wrappedKeyPq = await toBase64(w.wrappedKeyPq);
      out.signaturePq = await toBase64(w.signaturePq);
    }
    return out;
  }

  /** Verifica la clave X-Wing de otra persona con su Ed25519 antes de usarla. */
  private async checkedRecipient(r: WrapRecipient) {
    if (r.pqPublicKey) {
      const ok = await verifyPqPublicKey({
        userId: r.userId,
        keyVersion: r.userKeyVersion,
        publicKey: r.pqPublicKey,
        signature: r.pqPublicKeySignature ?? new Uint8Array(0),
        signPublicKey: r.signingPublicKey,
      });
      if (!ok) throw new UnverifiedPqKeyError();
    } else if (r.pqComplete) {
      throw new UnverifiedPqKeyError();
    }
    return { userId: r.userId, publicKey: r.publicKey, pqPublicKey: r.pqPublicKey, pqComplete: r.pqComplete };
  }

  /** Vuelve a abrir las claves de los hogares (p. ej. tras una rotación o al recibir acceso a uno nuevo). */
  async reloadHouseholdKeys(me: MeResponse): Promise<void> {
    const identity = this.identity();
    if (identity) await this.loadHouseholdKeys(me, identity);
  }

  /** Mi huella (para que otro miembro la verifique antes de darme acceso). */
  async myFingerprint(): Promise<string | null> {
    const identity = this.identity();
    return identity ? keyFingerprint(identity.boxPublicKey, identity.signPublicKey) : null;
  }

  /** Envuelve TODAS las versiones de la clave de un hogar para otro miembro, firmadas por mí. */
  async wrapAllVersionsFor(householdId: string, recipient: WrapRecipient) {
    const versions = this.householdKeys.get(householdId);
    if (!versions || versions.size === 0) throw new Error('No tengo las claves de este hogar');
    const r = await this.checkedRecipient(recipient);
    return Promise.all([...versions.entries()].map(async ([version, householdKey]) => ({ version, ...(await this.wrapFor(householdId, version, householdKey, r)) })));
  }

  /** Genera la versión nueva de la clave del hogar y la envuelve para cada miembro activo. */
  async rotationFor(householdId: string, version: number, members: WrapRecipient[]) {
    const householdKey = await generateHouseholdKey();
    try {
      const memberKeys = await Promise.all(
        members.map(async (m) => ({ userId: m.userId, ...(await this.wrapFor(householdId, version, householdKey, await this.checkedRecipient(m))) })),
      );
      return { version, memberKeys };
    } finally {
      (await getSodium()).memzero(householdKey);
    }
  }

  private requireIdentity(): Identity {
    const identity = this.identity();
    if (!identity) throw new Error('La bóveda está bloqueada');
    return identity;
  }

  private async expectedPublicKeys(me: MeResponse) {
    return {
      boxPublicKey: await fromBase64(me.keys.publicKey),
      signPublicKey: await fromBase64(me.keys.signingPublicKey),
    };
  }

  /** Tras el registro: las claves ya están en memoria, no hace falta derivarlas de nuevo. */
  setUnlocked(identity: Identity, householdKeys: Map<string, Map<number, Uint8Array>>) {
    this.householdKeys = householdKeys;
    this.identity.set(identity);
    void persistIdentity(identity);
  }

  householdKey(householdId: string, version: number): Uint8Array {
    const key = this.householdKeys.get(householdId)?.get(version);
    if (!key) throw new Error('No tienes acceso a la clave de este hogar');
    return key;
  }

  async lock(): Promise<void> {
    await forgetIdentity();
    const s = await getSodium();
    const identity = this.identity();
    if (identity) await wipeIdentity(identity);
    for (const versions of this.householdKeys.values()) for (const key of versions.values()) s.memzero(key);
    this.householdKeys = new Map();
    this.identity.set(null);
    this.gen.update((g) => g + 1);
  }

  private async loadHouseholdKeys(me: MeResponse, identity: Identity) {
    const keys = new Map<string, Map<number, Uint8Array>>();
    for (const household of me.households) {
      if (household.status !== 'ACTIVE') continue;
      const versions = new Map<number, Uint8Array>();
      for (const mk of household.memberKeys) {
        // Si la envolví yo, confío en MI clave pública (ya verificada al abrir mis privadas),
        // no en la que informa el servidor.
        const signerPublicKey =
          mk.wrappedById === me.user.id
            ? identity.signPublicKey
            : mk.wrappedBySigningPublicKey && (await fromBase64(mk.wrappedBySigningPublicKey));
        if (!signerPublicKey) continue;
        const common = { householdId: household.id, version: mk.version, userId: me.user.id, signerPublicKey, identity };
        // Preferir el poscuántico; el clásico, mientras exista (migración en curso o sin migrar).
        const key =
          mk.wrappedKeyPq && mk.signaturePq && identity.pq
            ? await unwrapHouseholdKeyPq({ ...common, wrappedKeyPq: await fromBase64(mk.wrappedKeyPq), signaturePq: await fromBase64(mk.signaturePq) })
            : mk.wrappedKey && mk.signature
              ? await unwrapHouseholdKey({ ...common, wrappedKey: await fromBase64(mk.wrappedKey), signature: await fromBase64(mk.signature) })
              : null;
        if (key) versions.set(mk.version, key);
      }
      keys.set(household.id, versions);
    }
    this.householdKeys = keys;
  }
}

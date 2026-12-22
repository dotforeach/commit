import { createCipheriv, createDecipheriv, createHmac, hkdfSync, randomBytes, timingSafeEqual } from 'node:crypto';

/** TOTP de RFC 6238 (HMAC-SHA1, 6 dígitos, 30 s): lo que entienden Google Authenticator, Authy, 1Password, etc. */
const STEP_SECONDS = 30;
const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

export function base32Encode(bytes: Uint8Array): string {
  let bits = 0;
  let value = 0;
  let out = '';
  for (const b of bytes) {
    value = (value << 8) | b;
    bits += 8;
    while (bits >= 5) {
      out += ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) out += ALPHABET[(value << (5 - bits)) & 31];
  return out;
}

export function base32Decode(text: string): Buffer {
  let bits = 0;
  let value = 0;
  const out: number[] = [];
  for (const ch of text.toUpperCase().replace(/=+$/, '')) {
    const i = ALPHABET.indexOf(ch);
    if (i < 0) throw new Error('base32 inválido');
    value = (value << 5) | i;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

/** Secreto nuevo de 160 bits (el tamaño de la clave HMAC-SHA1), en base32. */
export const generateTotpSecret = () => base32Encode(randomBytes(20));

export const totpStep = (nowMs = Date.now()) => Math.floor(nowMs / 1000 / STEP_SECONDS);

export function totpCode(secretBase32: string, step: number): string {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(step));
  const h = createHmac('sha1', base32Decode(secretBase32)).update(counter).digest();
  const o = h[h.length - 1]! & 15;
  const n = ((h[o]! & 127) << 24) | (h[o + 1]! << 16) | (h[o + 2]! << 8) | h[o + 3]!;
  return String(n % 1_000_000).padStart(6, '0');
}

/** Paso en el que `code` es válido (tolera ±1 paso de reloj), o null. Compara en tiempo constante. */
export function verifyTotp(secretBase32: string, code: string, nowMs = Date.now()): number | null {
  if (!/^\d{6}$/.test(code)) return null;
  const given = Buffer.from(code);
  const now = totpStep(nowMs);
  let found: number | null = null;
  for (const step of [now - 1, now, now + 1]) {
    if (timingSafeEqual(given, Buffer.from(totpCode(secretBase32, step)))) found = step;
  }
  return found;
}

export const otpauthUri = (secretBase32: string, account: string) =>
  `otpauth://totp/Commit:${encodeURIComponent(account)}?secret=${secretBase32}&issuer=Commit&algorithm=SHA1&digits=6&period=${STEP_SECONDS}`;

// ── El secreto se guarda cifrado (AES-256-GCM) con una clave derivada de JWT_SECRET ──
const key = (jwtSecret: string, purpose: string) => Buffer.from(hkdfSync('sha256', jwtSecret, '', purpose, 32));

export function sealSecret(jwtSecret: string, secretBase32: string): Uint8Array<ArrayBuffer> {
  const iv = randomBytes(12);
  const c = createCipheriv('aes-256-gcm', key(jwtSecret, 'commit-admin-totp'), iv);
  const ct = Buffer.concat([c.update(secretBase32, 'utf8'), c.final()]);
  return new Uint8Array(Buffer.concat([iv, c.getAuthTag(), ct]));
}

export function openSecret(jwtSecret: string, sealed: Uint8Array): string {
  const buf = Buffer.from(sealed);
  const d = createDecipheriv('aes-256-gcm', key(jwtSecret, 'commit-admin-totp'), buf.subarray(0, 12));
  d.setAuthTag(buf.subarray(12, 28));
  return Buffer.concat([d.update(buf.subarray(28)), d.final()]).toString('utf8');
}

// ── Sesión del panel: cookie firmada (HMAC) y de corta vida ──
export const ADMIN_SESSION_MS = 8 * 3600 * 1000;

export function signSession(jwtSecret: string, userId: string, nowMs = Date.now()): string {
  const body = Buffer.from(JSON.stringify({ u: userId, exp: nowMs + ADMIN_SESSION_MS })).toString('base64url');
  const sig = createHmac('sha256', key(jwtSecret, 'commit-admin-session')).update(body).digest('base64url');
  return `${body}.${sig}`;
}

/** El id de usuario de una sesión válida y vigente, o null. */
export function verifySession(jwtSecret: string, token: string | undefined, nowMs = Date.now()): string | null {
  if (!token) return null;
  const [body, sig, extra] = token.split('.');
  if (!body || !sig || extra !== undefined) return null;
  const expected = createHmac('sha256', key(jwtSecret, 'commit-admin-session')).update(body).digest();
  const given = Buffer.from(sig, 'base64url');
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
  try {
    const { u, exp } = JSON.parse(Buffer.from(body, 'base64url').toString()) as { u?: unknown; exp?: unknown };
    return typeof u === 'string' && typeof exp === 'number' && exp > nowMs ? u : null;
  } catch {
    return null;
  }
}

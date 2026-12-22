import { base32Decode, base32Encode, openSecret, otpauthUri, sealSecret, signSession, totpCode, verifySession, verifyTotp } from './totp.js';

const SECRET = 'a'.repeat(32);

describe('totp', () => {
  it('coincide con los vectores de RFC 6238 (SHA1, secreto "12345678901234567890")', () => {
    const s = base32Encode(Buffer.from('12345678901234567890'));
    expect(totpCode(s, Math.floor(59 / 30))).toBe('287082');
    expect(totpCode(s, Math.floor(1111111109 / 30))).toBe('081804');
    expect(totpCode(s, Math.floor(20000000000 / 30))).toBe('353130');
  });

  it('base32 ida y vuelta', () => {
    const b = Buffer.from([1, 2, 3, 250, 251, 252, 0, 9, 8, 7]);
    expect(base32Decode(base32Encode(b))).toEqual(b);
  });

  it('acepta ±1 paso y rechaza el resto y los formatos inválidos', () => {
    const s = base32Encode(Buffer.from('12345678901234567890'));
    const now = 1_700_000_000_000;
    const step = Math.floor(now / 30000);
    expect(verifyTotp(s, totpCode(s, step), now)).toBe(step);
    expect(verifyTotp(s, totpCode(s, step - 1), now)).toBe(step - 1);
    expect(verifyTotp(s, totpCode(s, step + 2), now)).toBeNull();
    expect(verifyTotp(s, '12345', now)).toBeNull();
    expect(verifyTotp(s, 'abcdef', now)).toBeNull();
  });

  it('el secreto cifrado se abre solo con la misma clave', () => {
    const sealed = sealSecret(SECRET, 'JBSWY3DPEHPK3PXP');
    expect(openSecret(SECRET, sealed)).toBe('JBSWY3DPEHPK3PXP');
    expect(() => openSecret('b'.repeat(32), sealed)).toThrow();
  });

  it('la sesión vence, y una firma o clave distinta no pasa', () => {
    const t = signSession(SECRET, 'u1', 1000);
    expect(verifySession(SECRET, t, 2000)).toBe('u1');
    expect(verifySession(SECRET, t, 1000 + 9 * 3600 * 1000)).toBeNull();
    expect(verifySession('b'.repeat(32), t, 2000)).toBeNull();
    expect(verifySession(SECRET, t.replace(/.$/, (c) => (c === 'A' ? 'B' : 'A')), 2000)).toBeNull();
    expect(verifySession(SECRET, undefined)).toBeNull();
  });

  it('otpauth lleva el emisor y el secreto', () => {
    expect(otpauthUri('ABC', 'yo@x.com')).toContain('secret=ABC&issuer=Commit');
  });
});

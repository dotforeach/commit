import { directKeySignedMessage, openDirectKey, wrapDirectKey } from './direct-key';
import { generateIdentity } from './identity';
import { generatePqKeys } from './pq';
import { getSodium } from './sodium';

describe('clave de conversación privada (X-Wing)', () => {
  it('cada persona abre su copia; la firma ata hogar, destinataria y la otra persona', async () => {
    const s = await getSodium();
    const ana = { ...(await generateIdentity()), pq: await generatePqKeys() };
    const beto = { ...(await generateIdentity()), pq: await generatePqKeys() };
    const key = s.randombytes_buf(32);
    const forBeto = await wrapDirectKey({ key, householdId: 'h', userId: 'beto', peerId: 'ana', recipientPqPublicKey: beto.pq.publicKey, signer: ana });
    const open = (o: Partial<Parameters<typeof openDirectKey>[0]> = {}) =>
      openDirectKey({ ...forBeto, householdId: 'h', userId: 'beto', peerId: 'ana', signerPublicKey: ana.signPublicKey, identity: beto, ...o });
    expect(await open()).toEqual(key);
    await expect(open({ identity: ana })).rejects.toThrow(); // no es su copia
    await expect(open({ signerPublicKey: beto.signPublicKey })).rejects.toThrow(/firma/);
    await expect(open({ peerId: 'carla' })).rejects.toThrow(/firma/); // otra conversación
    await expect(open({ householdId: 'h2' })).rejects.toThrow(/firma/);
  });

  it('el mensaje firmado tiene el prefijo esperado por el backend', () => {
    expect(new TextDecoder().decode(directKeySignedMessage('h', 'u', 'p', new Uint8Array(0)))).toBe('finanzas:direct-key:v1:h:u:p:');
  });
});

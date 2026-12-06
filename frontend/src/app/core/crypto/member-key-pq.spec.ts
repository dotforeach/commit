import { generateIdentity } from './identity';
import { generateHouseholdKey, memberKeyPqSignedMessage, unwrapHouseholdKeyPq, wrapHouseholdKeyPq } from './member-key';
import { generatePqKeys } from './pq';

describe('envoltorio poscuántico de la clave del hogar', () => {
  it('lo abre solo quien lo recibe, si lo firmó quien dice y para ese hogar, versión y persona', async () => {
    const admin = await generateIdentity();
    const member = { ...(await generateIdentity()), pq: await generatePqKeys() };
    const intruder = { ...(await generateIdentity()), pq: await generatePqKeys() };
    const householdKey = await generateHouseholdKey();
    const args = { householdId: 'h1', version: 2, userId: 'u1' };
    const w = await wrapHouseholdKeyPq({ householdKey, ...args, recipientUserId: 'u1', recipientPqPublicKey: member.pq.publicKey, signer: admin });

    const open = (o: Partial<Parameters<typeof unwrapHouseholdKeyPq>[0]> = {}) =>
      unwrapHouseholdKeyPq({ ...w, ...args, signerPublicKey: admin.signPublicKey, identity: member, ...o });
    expect(await open()).toEqual(householdKey);
    await expect(open({ identity: intruder })).rejects.toThrow();
    await expect(open({ signerPublicKey: intruder.signPublicKey })).rejects.toThrow(/firma/);
    await expect(open({ version: 3 })).rejects.toThrow();
    await expect(open({ userId: 'u2' })).rejects.toThrow();
    await expect(open({ householdId: 'h2' })).rejects.toThrow();
  });

  it('la firma usa el prefijo v2 (no sirve para el formato clásico)', () => {
    const msg = new TextDecoder().decode(memberKeyPqSignedMessage('h', 1, 'u', new Uint8Array(0)));
    expect(msg).toBe('finanzas:member-key:v2:h:1:u:');
  });
});

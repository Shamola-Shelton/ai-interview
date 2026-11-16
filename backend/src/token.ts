// Install tokens: `v1.<installId>.<issuedAtSeconds>.<hmac>`, signed with
// TOKEN_SECRET. Stateless, so verifying one needs no storage lookup.
// Rotating TOKEN_SECRET logs every install out; the app re-registers.

const encoder = new TextEncoder();

export const installIdPattern = /^[A-Za-z0-9_-]{16,64}$/;

/** Tokens older than this are refused and the app registers again. */
export const tokenMaxAgeSeconds = 90 * 24 * 60 * 60;

function toBase64Url(bytes: ArrayBuffer): string {
  let s = '';
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function fromBase64Url(text: string): Uint8Array | null {
  try {
    const s = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(s, (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
}

function key(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign', 'verify'],
  );
}

export async function issueToken(
  secret: string,
  installId: string,
  nowSeconds: number,
): Promise<string> {
  const payload = `v1.${installId}.${nowSeconds}`;
  const sig = await crypto.subtle.sign(
    'HMAC',
    await key(secret),
    encoder.encode(payload),
  );
  return `${payload}.${toBase64Url(sig)}`;
}

/** The install id the token was issued to, or null if it is not valid. */
export async function verifyToken(
  secret: string,
  token: string,
  nowSeconds: number,
): Promise<string | null> {
  const parts = token.split('.');
  if (parts.length !== 4 || parts[0] !== 'v1') return null;
  const [, installId, issued, sigText] = parts;
  if (!installIdPattern.test(installId)) return null;
  const issuedAt = Number(issued);
  if (!Number.isInteger(issuedAt)) return null;
  if (issuedAt > nowSeconds + 300) return null;
  if (nowSeconds - issuedAt > tokenMaxAgeSeconds) return null;
  const sig = fromBase64Url(sigText);
  if (!sig) return null;
  // crypto.subtle.verify compares in constant time.
  const ok = await crypto.subtle.verify(
    'HMAC',
    await key(secret),
    sig,
    encoder.encode(`v1.${installId}.${issued}`),
  );
  return ok ? installId : null;
}

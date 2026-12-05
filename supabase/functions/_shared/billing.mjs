export const PRICES = Object.freeze({basic:'pri_01m8xxhnvxgkg11bgcyyn33000',pro:'pri_01m8xxk8sxw2ajp8hev785w4a6'});
export function planForItems(items) {
  if (!Array.isArray(items) || items.length !== 1 || items[0].quantity !== 1) return null;
  return Object.keys(PRICES).find(p => PRICES[p] === items[0].price?.id) || null;
}
export async function verifySignature(raw, header, secret, now = Date.now()) {
  if (!secret || !header) return false;
  const pairs = header.split(';').map(p => p.trim().split('='));
  const ts = pairs.find(p => p[0] === 'ts')?.[1];
  if (!/^\d+$/.test(ts || '') || Math.abs(now/1000-Number(ts)) > 300) return false;
  const key = await crypto.subtle.importKey('raw',new TextEncoder().encode(secret),{name:'HMAC',hash:'SHA-256'},false,['verify']);
  const bytes = new TextEncoder().encode(`${ts}:${raw}`);
  for (const [kind, hex] of pairs) {
    if (kind !== 'h1' || !/^[0-9a-f]{64}$/i.test(hex)) continue;
    const sig = Uint8Array.from(hex.match(/../g).map(x => parseInt(x,16)));
    if (await crypto.subtle.verify('HMAC',key,sig,bytes)) return true;
  }
  return false;
}

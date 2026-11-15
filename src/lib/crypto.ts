// Client-side E2EE using WebCrypto: ECDH (P-256) → AES-256-GCM.
// The private key is stored ONLY in this browser (local-first); the server sees ciphertext.

const KEY_PREFIX = "chatpro:priv:";
const keyCache = new Map<string, CryptoKey>();

const b64 = (buf: ArrayBuffer | Uint8Array) => {
  const bytes = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
  let s = "";
  bytes.forEach((b) => (s += String.fromCharCode(b)));
  return btoa(s);
};
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

export function cryptoAvailable() {
  return typeof window !== "undefined" && !!window.crypto?.subtle;
}

export function hasPrivateKey(username: string) {
  return !!localStorage.getItem(KEY_PREFIX + username);
}

/** Returns the public JWK JSON; creates + stores a private key if none exists for this username. */
export async function ensureKeyPair(username: string): Promise<string> {
  const stored = localStorage.getItem(KEY_PREFIX + username);
  if (stored) {
    const { pub } = JSON.parse(stored) as { pub: string; priv: string };
    return pub;
  }
  const kp = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveKey"]);
  const pub = JSON.stringify(await crypto.subtle.exportKey("jwk", kp.publicKey));
  const priv = JSON.stringify(await crypto.subtle.exportKey("jwk", kp.privateKey));
  localStorage.setItem(KEY_PREFIX + username, JSON.stringify({ pub, priv }));
  keyCache.clear();
  return pub;
}

async function sessionKey(myUsername: string, theirPublicJwk: string): Promise<CryptoKey> {
  const cacheId = myUsername + "|" + theirPublicJwk;
  const hit = keyCache.get(cacheId);
  if (hit) return hit;
  const stored = localStorage.getItem(KEY_PREFIX + myUsername);
  if (!stored) throw new Error("no-key");
  const { priv } = JSON.parse(stored) as { priv: string };
  const myPriv = await crypto.subtle.importKey(
    "jwk",
    JSON.parse(priv),
    { name: "ECDH", namedCurve: "P-256" },
    false,
    ["deriveKey"],
  );
  const theirPub = await crypto.subtle.importKey(
    "jwk",
    JSON.parse(theirPublicJwk),
    { name: "ECDH", namedCurve: "P-256" },
    false,
    [],
  );
  const key = await crypto.subtle.deriveKey(
    { name: "ECDH", public: theirPub },
    myPriv,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  );
  keyCache.set(cacheId, key);
  return key;
}

export async function encryptText(me: string, theirPub: string, text: string) {
  const key = await sessionKey(me, theirPub);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, new TextEncoder().encode(text));
  return { ciphertext: b64(ct), iv: b64(iv) };
}

export async function decryptText(me: string, theirPub: string, ciphertext: string, iv: string): Promise<string | null> {
  try {
    const key = await sessionKey(me, theirPub);
    const clear = await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(iv) as BufferSource }, key, unb64(ciphertext) as BufferSource);
    return new TextDecoder().decode(clear);
  } catch {
    return null;
  }
}

// ── App PIN lock (stored hashed, locally) ──
const PIN_KEY = "chatpro:pin";
async function hashPin(pin: string, salt: string) {
  const enc = new TextEncoder().encode(salt + ":" + pin);
  const base = await crypto.subtle.importKey("raw", enc, "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt: new TextEncoder().encode(salt), iterations: 120000 },
    base,
    256,
  );
  return b64(bits);
}
export const hasPin = () => !!localStorage.getItem(PIN_KEY);
export async function setPin(pin: string) {
  const salt = b64(crypto.getRandomValues(new Uint8Array(12)));
  localStorage.setItem(PIN_KEY, salt + ":" + (await hashPin(pin, salt)));
}
export function clearPin() {
  localStorage.removeItem(PIN_KEY);
}
export async function checkPin(pin: string) {
  const v = localStorage.getItem(PIN_KEY);
  if (!v) return true;
  const [salt, hash] = v.split(":");
  return (await hashPin(pin, salt)) === hash;
}

// A small App Store Connect API client (JWT auth, JSON:API requests) for ios/scripts/asc.ts.
// Key: ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8, never in the repo.

export const ASC_KEY_ID = Deno.env.get("ASC_KEY_ID") ?? "BCFK7L5766";
export const ASC_ISSUER_ID = Deno.env.get("ASC_ISSUER_ID") ?? "7bcd4bd0-9fd1-4033-a301-8d2cced2f4e5";
const BASE = "https://api.appstoreconnect.apple.com";

function base64url(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

let cached: { token: string; expires: number } | undefined;

async function token(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expires - 60 > now) return cached.token;
  const home = Deno.env.get("HOME");
  const pem = await Deno.readTextFile(`${home}/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8`);
  const der = Uint8Array.from(atob(pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/\s+/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const exp = now + 15 * 60;
  const header = base64url(JSON.stringify({ alg: "ES256", kid: ASC_KEY_ID, typ: "JWT" }));
  const payload = base64url(JSON.stringify({ iss: ASC_ISSUER_ID, iat: now, exp, aud: "appstoreconnect-v1" }));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${payload}`));
  cached = { token: `${header}.${payload}.${base64url(new Uint8Array(signature))}`, expires: exp };
  return cached.token;
}

export class AscError extends Error {
  constructor(readonly status: number, readonly body: unknown, path: string) {
    super(`${status} on ${path}: ${JSON.stringify(body)}`);
  }
}

// deno-lint-ignore no-explicit-any
export type Json = any;

export async function asc(method: string, path: string, body?: unknown): Promise<Json> {
  const response = await fetch(path.startsWith("http") ? path : `${BASE}${path}`, {
    method,
    headers: { Authorization: `Bearer ${await token()}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  const json = text ? JSON.parse(text) : null;
  if (!response.ok) throw new AscError(response.status, json, `${method} ${path}`);
  return json;
}

/** Every page of a list endpoint. */
export async function all(path: string): Promise<Json[]> {
  const items: Json[] = [];
  let next: string | undefined = path;
  while (next) {
    const page: Json = await asc("GET", next);
    items.push(...(page.data ?? []));
    next = page.links?.next;
  }
  return items;
}

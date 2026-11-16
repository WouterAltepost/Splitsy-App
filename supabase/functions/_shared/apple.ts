// Sign in with Apple, server side: the client secret (an ES256 JWT signed with the Sign in with Apple key), the
// authorization-code exchange for a refresh token, and revoking that token when an account is deleted
// (App Store guideline 5.1.1(v)). Secrets: APPLE_TEAM_ID, APPLE_SIWA_KEY_ID, APPLE_SIWA_PRIVATE_KEY (the .p8 file).

const APPLE = "https://appleid.apple.com";

/** The bundle IDs the app signs in with (Release, Debug). The code is only valid for the one that requested it. */
export const APPLE_CLIENT_IDS = ["com.altepost.GSPOT", "com.altepost.GSPOT.dev"];

function base64url(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function signingKey(): Promise<CryptoKey> {
  const pem = (Deno.env.get("APPLE_SIWA_PRIVATE_KEY") ?? "").replace(/\\n/g, "\n");
  const body = pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/\s+/g, "");
  if (!body) throw new Error("APPLE_SIWA_PRIVATE_KEY is not set");
  const der = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
}

/** A client secret for Apple's token endpoints, valid for 5 minutes. */
export async function clientSecret(clientId: string, now = new Date()): Promise<string> {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_SIWA_KEY_ID");
  if (!teamId || !keyId) throw new Error("APPLE_TEAM_ID or APPLE_SIWA_KEY_ID is not set");
  const iat = Math.floor(now.getTime() / 1000);
  const header = base64url(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" }));
  const payload = base64url(JSON.stringify({ iss: teamId, iat, exp: iat + 300, aud: APPLE, sub: clientId }));
  // WebCrypto's ECDSA signature is already the raw r||s form JWS wants.
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    await signingKey(),
    new TextEncoder().encode(`${header}.${payload}`),
  );
  return `${header}.${payload}.${base64url(new Uint8Array(signature))}`;
}

async function post(path: string, form: Record<string, string>): Promise<Response> {
  return await fetch(`${APPLE}${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(form),
    signal: AbortSignal.timeout(15_000),
  });
}

/** Exchanges the app's one-time authorization code for a refresh token. */
export async function exchangeCode(code: string, clientId: string): Promise<string> {
  const response = await post("/auth/token", {
    client_id: clientId,
    client_secret: await clientSecret(clientId),
    code,
    grant_type: "authorization_code",
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok || typeof body.refresh_token !== "string") {
    throw new Error(`Apple token exchange failed (${response.status}): ${body.error ?? "no refresh_token"}`);
  }
  return body.refresh_token;
}

/** Revokes a refresh token, which also ends the app's link to the Apple ID. */
export async function revokeToken(refreshToken: string, clientId: string): Promise<void> {
  const response = await post("/auth/revoke", {
    client_id: clientId,
    client_secret: await clientSecret(clientId),
    token: refreshToken,
    token_type_hint: "refresh_token",
  });
  if (!response.ok) {
    throw new Error(`Apple token revoke failed (${response.status}): ${await response.text()}`);
  }
}

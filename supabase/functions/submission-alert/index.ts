// Tells reviewers' phones that a dive site was submitted ({"site": id}), a
// diver's that the team edited their site, and reviewers' that the diver
// rejected an edit ({"edit": id}). Called by the database
// (supabase/migrations/20270102020000_review_push.sql and
// 20270102100000_site_edits.sql), never by the app. Deploy with JWT checking off: the shared secret, which the
// database checks (20270102030000_review_push_secret.sql), is the check.
//
// Secrets: APNS_KEY (the .p8 file's text), APNS_KEY_ID, APPLE_TEAM_ID, APP_BUNDLE_ID.
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

type Event = "submitted" | "edited" | "rejected";
type Target = { event?: Event; site_name: string | null; token: string; environment: string; waiting: number };

const env = (name: string) => {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} is not set`);
  return value;
};

const base64url = (data: Uint8Array | string) => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
};

/** Apple's provider token (ES256), valid for an hour. */
export async function providerToken(pem: string, keyID: string, teamID: string, now = Date.now()) {
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----|\\n|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const unsigned = `${base64url(JSON.stringify({ alg: "ES256", kid: keyID }))}.${base64url(JSON.stringify({ iss: teamID, iat: Math.floor(now / 1000) }))}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

// Apple refuses a new token more often than every 20 minutes.
let cached: { token: string; made: number } | undefined;
async function currentToken() {
  if (!cached || Date.now() - cached.made > 40 * 60_000) {
    cached = { token: await providerToken(env("APNS_KEY"), env("APNS_KEY_ID"), env("APPLE_TEAM_ID")), made: Date.now() };
  }
  return cached.token;
}

class Forbidden extends Error {}

async function rpc(name: string, body: unknown) {
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (response.status === 401 || response.status === 403) throw new Forbidden();
  if (!response.ok) throw new Error(`${name}: ${response.status} ${await response.text()}`);
  return response.status === 204 ? null : await response.json();
}

// `link` is where a tap leads (PelagicKit AppLink).
const messages: Record<Event, { title: string; empty: string; link: string }> = {
  submitted: { title: "New dive site to review", empty: "Tap to open the review list", link: "divelog://review" },
  edited: { title: "Your dive site was edited", empty: "Tap to see what changed", link: "divelog://site-edits" },
  rejected: { title: "A diver rejected your edits", empty: "Tap to open the review list", link: "divelog://review" },
};

async function send(target: Target, id: string) {
  const message = messages[target.event ?? "submitted"];
  const host = target.environment === "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com";
  const response = await fetch(`https://${host}/3/device/${target.token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await currentToken()}`,
      "apns-topic": env("APP_BUNDLE_ID"),
      "apns-push-type": "alert",
      "apns-collapse-id": id,
    },
    body: JSON.stringify({
      link: message.link,
      aps: { alert: { title: message.title, body: target.site_name ?? message.empty }, sound: "default", badge: target.waiting },
    }),
  });
  if (response.ok) return true;
  const { reason } = await response.json().catch(() => ({ reason: "unknown" }));
  console.error(`Apple refused a notification: ${response.status} ${reason}`);
  if (response.status === 410) await rpc("forget_review_device", { device_token: target.token });
  return false;
}

export async function handle(request: Request): Promise<Response> {
  const secret = request.headers.get("x-alert-secret");
  if (!secret) return new Response("Forbidden", { status: 403 });
  const { site, edit } = await request.json().catch(() => ({}));
  const id = site ?? edit;
  if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) return new Response("Bad request", { status: 400 });
  let targets: Target[];
  try {
    targets = site ? await rpc("submission_alert_targets", { site, secret }) : await rpc("site_edit_alert_targets", { edit, secret });
  } catch (error) {
    if (error instanceof Forbidden) return new Response("Forbidden", { status: 403 });
    throw error;
  }
  const sent = await Promise.allSettled(targets.map((target) => send(target, id)));
  for (const result of sent) if (result.status === "rejected") console.error(result.reason);
  return Response.json({ targets: targets.length, sent: sent.filter((r) => r.status === "fulfilled" && r.value).length });
}

export default { fetch: handle };

// deno test --allow-env supabase/functions/submission-alert
import { handle } from "./index.ts";

const assert = (ok: boolean, rule: string) => { if (!ok) throw new Error(rule); };
const site = "20000000-0000-0000-0000-000000000001";
const post = (secret: string, body: unknown) =>
  handle(new Request("http://localhost", { method: "POST", headers: { "x-alert-secret": secret }, body: JSON.stringify(body) }));

Deno.test("only the database gets in, and each phone gets a signed notification", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]) as CryptoKeyPair;
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der))}\n-----END PRIVATE KEY-----`;
  const settings = { APNS_KEY: pem, APNS_KEY_ID: "KEY", APPLE_TEAM_ID: "TEAM", APP_BUNDLE_ID: "com.example.app", SUPABASE_URL: "http://db", SUPABASE_SERVICE_ROLE_KEY: "service" };
  for (const [name, value] of Object.entries(settings)) Deno.env.set(name, value);

  const calls: { url: string; init: RequestInit }[] = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = ((url: string, init: RequestInit) => {
    calls.push({ url, init });
    if (url.endsWith("submission_alert_targets")) {
      if (JSON.parse(init.body as string).secret !== "right") return Promise.resolve(Response.json({ code: "42501" }, { status: 403 }));
      return Promise.resolve(Response.json([
        { site_name: "Sample Wall (placeholder)", token: "aa", environment: "sandbox", waiting: 2 },
        { site_name: "Sample Wall (placeholder)", token: "bb", environment: "production", waiting: 2 },
      ]));
    }
    if (url.endsWith("site_edit_alert_targets")) {
      return Promise.resolve(Response.json([{ event: "edited", site_name: "Sample Wall (placeholder)", token: "cc", environment: "production", waiting: 1 }]));
    }
    if (url.endsWith("/bb")) return Promise.resolve(Response.json({ reason: "Unregistered" }, { status: 410 }));
    return Promise.resolve(new Response(null, { status: url.includes("/rpc/") ? 204 : 200 }));
  }) as typeof fetch;

  try {
    assert((await post("wrong", { site })).status === 403, "a wrong secret is refused");
    assert((await post("right", { site: "x" })).status === 400, "a bad id is refused");
    assert(!calls.some((c) => c.url.includes("push.apple.com")), "refused calls reach nobody");

    const answer = await (await post("right", { site })).json();
    assert(answer.targets === 2 && answer.sent === 1, "one sent, one phone gone");
    const urls = calls.map((c) => c.url);
    assert(urls.includes("https://api.sandbox.push.apple.com/3/device/aa"), "sandbox phone");
    assert(urls.includes("https://api.push.apple.com/3/device/bb"), "production phone");
    assert(urls.some((u) => u.endsWith("/rpc/forget_review_device")), "a phone without the app is forgotten");

    const push = calls.find((c) => c.url.endsWith("/aa"))!;
    assert(JSON.parse(push.init.body as string).aps.badge === 2, "the icon shows how many sites wait");
    assert(JSON.parse(push.init.body as string).link === "divelog://review", "a tap opens the queue");
    assert((await (await post("right", { edit: site })).json()).sent === 1, "the diver is told about an edit");
    const edited = JSON.parse(calls.find((c) => c.url.endsWith("/cc"))!.init.body as string);
    assert(edited.aps.alert.title === "Your dive site was edited" && edited.link === "divelog://site-edits", "a tap opens the changes");
    const [header, claims, signature] = (push.init.headers as Record<string, string>).authorization.slice(7).split(".");
    const bytes = (s: string) => Uint8Array.from(atob(s.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));
    assert(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, bytes(signature), new TextEncoder().encode(`${header}.${claims}`)), "signature");
    assert(JSON.parse(atob(claims)).iss === "TEAM", "team");
  } finally {
    globalThis.fetch = realFetch;
  }
});

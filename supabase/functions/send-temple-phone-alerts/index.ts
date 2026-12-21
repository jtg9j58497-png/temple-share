import { createClient } from "npm:@supabase/supabase-js@2.93.3";
import webPush from "npm:web-push@3.6.7";

const allowedHosts = new Set([
  "fcm.googleapis.com", "updates.push.services.mozilla.com", "web.push.apple.com",
]);

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  const token = request.headers.get("Authorization")?.match(/^Bearer ([a-f0-9]{64})$/)?.[1];
  if (!token) return new Response(null, { status: 401 });
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await client.rpc("take_temple_phone_alerts", { p_token: token });
  if (error) return new Response(null, { status: error.code === "42501" ? 401 : 503 });
  const { deliveries, public_key, private_key } = data;
  if (!deliveries.length) return new Response(null, { status: 204 });
  if (!public_key || !private_key) return new Response(null, { status: 503 });

  let sent = 0, retry = 0, expired = 0;
  await Promise.all(deliveries.map(async ({ id, kind, entity_id, subscription, attempts }: {
    id: string; kind: string; entity_id: string; subscription: { endpoint: string; keys: { p256dh: string; auth: string } }; attempts: number;
  }) => {
    let outcome = "done";
    const endpoint = new URL(subscription.endpoint);
    if (endpoint.protocol !== "https:" || endpoint.username || endpoint.password ||
        endpoint.port || !allowedHosts.has(endpoint.hostname)) {
      outcome = "expired";
    } else {
      try {
        await webPush.sendNotification(subscription, JSON.stringify({ kind, id: entity_id }), {
          TTL: 300,
          timeout: 10000,
          // Apple requires a decodable URL-safe Base64 topic; pad to a full 32-character block.
          // Keep the same per-kind coalescing behavior and leave other providers unchanged.
          topic: endpoint.hostname === "web.push.apple.com"
            ? ("temple-" + kind).padEnd(32, "_")
            : "temple-" + kind,
          vapidDetails: {
            subject: "https://jtg9j58497-png.github.io/temple-share/",
            publicKey: public_key,
            privateKey: private_key,
          },
        });
        sent++;
      } catch (cause) {
        const failure = cause as { statusCode?: number; body?: string; code?: string };
        const status = failure.statusCode;
        // Only log whitelisted provider identifiers and error categories. Never log subscriptions,
        // endpoints, credentials, response bodies, entity IDs, or personal information.
        const allowedReasons = new Set(["BadWebPushTopic","BadTopic","BadVapidToken","BadJWT","InvalidProviderToken","ExpiredProviderToken","BadDeviceToken","Unregistered","TooManyRequests","BadMessage","BadExpirationDate","InvalidToken","PayloadTooLarge","Forbidden","Unauthorized","BadRequest","ServiceUnavailable","InternalServerError","BadWebPushRequest"]);
        let reason = "unknown";
        try {
          const candidate = JSON.parse(failure.body || "{}").reason;
          if (allowedReasons.has(candidate)) reason = candidate;
        } catch { /* Other provider response formats are deliberately not logged. */ }
        const transport = ["ETIMEDOUT","ECONNRESET","ENOTFOUND","EAI_AGAIN","ECONNREFUSED"].includes(failure.code || "") ? failure.code : "unknown";
        console.warn(JSON.stringify({ event: "phone_push_failed", provider: endpoint.hostname, kind, attempt: attempts, status: Number.isInteger(status) ? status : null, reason, transport }));
        if (status === 404 || status === 410) outcome = "expired";
        else {
          retry++;
          return;
        }
      }
    }
    if (outcome === "expired") expired++;
    const result = await client.rpc("finish_temple_phone_alert", {
      p_id: id, p_attempt: attempts, p_outcome: outcome,
    });
    if (result.error) retry++;
  }));
  return Response.json({ sent, retry, expired }, { headers: { "Cache-Control": "no-store" } });
});

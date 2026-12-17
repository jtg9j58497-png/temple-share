import { createClient } from "npm:@supabase/supabase-js@2.93.3";

const origin = "https://jtg9j58497-png.github.io";
const redirectTo = origin + "/temple-share/pilot/auth-test.html";
const cors = {
  "Access-Control-Allow-Origin": origin,
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
function reply(status: number, body: Record<string, unknown>) {
  return Response.json(body, {status, headers: cors});
}
Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, {headers: cors});
  if (request.method !== "POST") return reply(405, {error: "Use POST."});
  const token = /^Bearer ([^\s]+)$/i.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!token) return reply(401, {error: "Sign in as an administrator."});
  const url = Deno.env.get("SUPABASE_URL")!;
  const options = {auth: {persistSession: false, autoRefreshToken: false}};
  const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    ...options, global: {headers: {Authorization: "Bearer " + token}},
  });
  try {
    const {data: {user}, error: authError} = await caller.auth.getUser(token);
    if (authError || !user || user.is_anonymous || !user.email_confirmed_at)
      return reply(401, {error: "Sign in with a verified account."});
    if (Number(request.headers.get("content-length")) > 4096 || !request.body)
      return reply(400, {error: "Invalid invitation request."});
    const reader = request.body.getReader();
    const buffer = new Uint8Array(4096);
    let n = 0;
    try {
      while (true) {
        const {done, value} = await reader.read();
        if (done) break;
        if (n + value.length > buffer.length) {await reader.cancel(); return reply(413, {error: "Request too large."});}
        buffer.set(value, n); n += value.length;
      }
    } finally { reader.releaseLock(); }
    let payload;
    try { payload = JSON.parse(new TextDecoder().decode(buffer.subarray(0,n))); }
    catch { return reply(400, {error: "Invalid invitation request."}); }
    const email = typeof payload?.email === "string" ? payload.email.trim().toLowerCase() : "";
    const ward = typeof payload?.ward_id === "string" ? payload.ward_id : "";
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(ward) || payload?.confirmed !== true)
      return reply(400, {error: "Confirm the email and choose a Ward."});
    if (email === user.email?.toLowerCase()) return reply(400, {error: "This is your own account."});
    const [{data: allowed, error: permissionError}, {data: wards, error: wardError}] = await Promise.all([
      caller.rpc("can_manage_membership", {p_ward_id: ward}),
      caller.rpc("list_wards"),
    ]);
    if (permissionError || wardError) return reply(503, {error: "Could not check administrator permission."});
    if (allowed !== true || !wards?.some((row: {ward_id: string}) => row.ward_id === ward.toLowerCase())) return reply(403, {error: "You cannot invite accounts for this Ward."});
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(url, serviceKey, options);
    // A keyed digest avoids retaining the recipient's plain email in the quota/audit table.
    const hashKey = await crypto.subtle.importKey("raw", new TextEncoder().encode(serviceKey),
      {name: "HMAC", hash: "SHA-256"}, false, ["sign"]);
    const digest = await crypto.subtle.sign("HMAC", hashKey, new TextEncoder().encode(email));
    const hash = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2,"0")).join("");
    const {data: attempt, error: reserveError} = await admin.rpc("reserve_account_invitation", {
      p_inviter_id: user.id, p_ward_id: ward, p_recipient_hash: hash,
    });
    if (reserveError || !attempt) {
      if (reserveError?.message === "not_authorized") return reply(403, {error: "You cannot invite accounts for this Ward."});
      if (reserveError?.message === "invitation_limit") return reply(429, {error: "Invitation limit reached or this address was recently invited. Wait before trying again."});
      return reply(503, {error: "Could not authorize the invitation. Try again later."});
    }
    // Re-check the role immediately before sending; do not expand service-role table grants.
    const {data: stillAllowed, error: recheckError} = await caller.rpc("can_manage_membership", {p_ward_id: ward});
    if (recheckError || stillAllowed !== true) {
      await admin.from("account_invitation_attempts").update({outcome: "failed"}).eq("id", attempt);
      return reply(recheckError ? 503 : 403, {error: "Could not confirm your current administrator permission."});
    }
    const {error: inviteError} = await admin.auth.admin.inviteUserByEmail(email, {redirectTo});
    const {error: auditError} = await admin.from("account_invitation_attempts")
      .update({outcome: inviteError ? "failed" : "sent"}).eq("id", attempt);
    if (auditError) console.error("Invitation audit update failed", auditError.code);
    if (inviteError) {
      if (inviteError.code === "over_email_send_rate_limit" || inviteError.status === 429)
        return reply(429, {error: "The email service has reached its sending limit. No invitation was sent. Please wait before trying again."});
      if (["email_exists", "user_already_exists"].includes(inviteError.code ?? ""))
        return reply(409, {error: "An account already exists for this email. Ask the member to sign in or reset their password."});
      return reply(502, {error: "The invitation was not confirmed by the email service. It may already have been sent. Check the address and inbox before trying again."});
    }
    return reply(200, {sent: true});
  } catch {
    return reply(503, {error: "Could not confirm the invitation. Check the recipient's inbox before retrying."});
  }
});

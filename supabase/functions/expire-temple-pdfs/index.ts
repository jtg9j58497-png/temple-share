import { createClient } from "npm:@supabase/supabase-js@2.93.3";

function reply(status: number, body: Record<string, number | string>) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, { error: "Use POST." });

  const minute = request.headers.get("x-temple-retention-minute") ?? "";
  const signature = request.headers.get("x-temple-retention-signature") ?? "";
  if (!/^[0-9]{1,12}$/.test(minute) || !/^[0-9a-f]{64}$/.test(signature)) {
    return reply(401, { error: "Unauthorized retention request." });
  }

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return reply(503, { error: "Retention service unavailable." });
  const client = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: paths, error } = await client.rpc("get_expired_temple_pdfs", {
    p_request_minute: Number(minute),
    p_signature: signature,
  });
  if (error?.code === "42501") return reply(401, { error: "Unauthorized retention request." });
  if (error || !Array.isArray(paths) || paths.length > 100 ||
      paths.some(path => typeof path !== "string" || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\/card$/.test(path))) {
    return reply(502, { error: "Could not read expired PDF cards." });
  }
  if (!paths.length) return reply(200, { selected: 0, deleted: 0 });

  const { data: deleted, error: deleteError } = await client.storage.from("temple-cards").remove(paths);
  if (deleteError) return reply(502, { error: "Could not remove expired PDF cards." });
  return reply(200, { selected: paths.length, deleted: deleted?.length ?? 0 });
});

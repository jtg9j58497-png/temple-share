import { createClient } from "npm:@supabase/supabase-js@2.93.3";
import { isValidCardPdf, MAX_PDF_BYTES } from "./pdf.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-ordinance-id",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function reply(status: number, error?: string) {
  return Response.json(error ? { error } : { uploaded: true }, {
    status,
    headers: { ...cors, "Cache-Control": "no-store" },
  });
}

async function isMissingObject(error: {
  status?: number;
  statusCode?: string;
  originalError?: unknown;
}): Promise<boolean> {
  const response = error.originalError instanceof Response ? error.originalError : null;
  if (error.status === 404 || response?.status === 404) return true;

  const body = await response?.json().catch(() => null);
  const code = error.statusCode ?? body?.code ?? body?.statusCode;
  return ["404", "NoSuchKey", "not_found"].includes(String(code));
}

async function readPdf(body: ReadableStream<Uint8Array>): Promise<Uint8Array | null> {
  const reader = body.getReader();
  const bytes = new Uint8Array(MAX_PDF_BYTES);
  let size = 0;
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) return bytes.subarray(0, size);
      if (size + value.length > MAX_PDF_BYTES) {
        await reader.cancel();
        return null;
      }
      bytes.set(value, size);
      size += value.length;
    }
  } finally {
    reader.releaseLock();
  }
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { headers: cors });
  if (request.method !== "GET" && request.method !== "POST") {
    return reply(405, "Use GET to download a PDF or POST to upload one.");
  }

  const authorization = request.headers.get("authorization");
  const token = /^Bearer ([^\s]+)$/i.exec(authorization ?? "")?.[1];
  if (!token) return reply(401, "Sign in to access PDF cards.");

  const options = { auth: { persistSession: false, autoRefreshToken: false } };
  const url = Deno.env.get("SUPABASE_URL")!;
  const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    ...options,
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: { user }, error: authError } = await caller.auth.getUser(token);
  if (authError || !user || user.is_anonymous) return reply(401, "Sign in to access PDF cards.");

  const id = request.headers.get("x-ordinance-id");
  if (!id || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(id)) {
    return reply(400, "A valid PDF card ID is required.");
  }
  const path = `${id}/card`;
  const privateStorage = () =>
    createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, options).storage.from("temple-cards");

  if (request.method === "GET") {
    const { data: allowed, error: accessError } = await caller.rpc("can_download_temple_card", {
      p_ordinance_id: id,
    });
    if (accessError) return reply(503, "Could not check PDF access. Try again.");
    if (!allowed) return reply(403, "PDF card unavailable.");

    const { data: file, error: downloadError } = await privateStorage().download(path);
    if (downloadError) {
      if (await isMissingObject(downloadError)) {
        return reply(404, "The PDF has not been uploaded.");
      }
      return reply(502, "Could not read the PDF. Try again.");
    }
    return new Response(file, {
      headers: {
        ...cors,
        "Content-Type": "application/octet-stream",
        "Content-Disposition": 'attachment; filename="temple-card.pdf"',
        "Cache-Control": "private, no-store",
        "X-Content-Type-Options": "nosniff",
      },
    });
  }

  if (request.headers.get("content-type") !== "application/pdf" || !request.body) {
    return reply(415, "Select a PDF file.");
  }
  if (Number(request.headers.get("content-length")) > MAX_PDF_BYTES) {
    return reply(413, "The PDF must be 5 MiB or smaller.");
  }

  const { data: draft, error: draftError } = await caller
    .from("shared_ordinances").select("ward_id").eq("id", id)
    .eq("contributor_id", user.id).eq("sharing_method", "card")
    .eq("status", "draft").is("volunteer_id", null)
    .is("published_at", null).eq("contributor_suspended", false).maybeSingle();
  if (draftError) return reply(503, "Could not check the PDF draft. Try again.");
  if (!draft) return reply(403, "PDF draft unavailable.");

  const { data: membership, error: membershipError } = await caller
    .from("memberships").select("id").eq("user_id", user.id)
    .eq("ward_id", draft.ward_id).eq("status", "verified").maybeSingle();
  if (membershipError) return reply(503, "Could not check membership. Try again.");
  if (!membership) return reply(403, "PDF draft unavailable.");

  const bytes = await readPdf(request.body).catch(() => undefined);
  if (bytes === undefined) return reply(400, "Could not read the PDF.");
  if (bytes === null) return reply(413, "The PDF must be 5 MiB or smaller.");
  if (!await isValidCardPdf(bytes)) {
    return reply(422, "The file must be a readable, unencrypted PDF with at least one page.");
  }

  const { error: uploadError } = await privateStorage().upload(path, bytes, {
    contentType: "application/pdf",
    cacheControl: "0",
    upsert: false,
  });
  if (uploadError) {
    if (uploadError.status === 409 || ["409", "Duplicate", "ResourceAlreadyExists"].includes(uploadError.statusCode ?? "")) {
      return reply(409, "A PDF already exists for this draft.");
    }
    return reply(502, "Could not store the PDF. Try again.");
  }
  return reply(201);
});

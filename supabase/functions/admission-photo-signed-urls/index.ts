import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, authorization, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  // Signed URLs are bearer credentials; never cache the response that contains them.
  "Cache-Control": "private, no-store",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: CORS });

async function readRequestBodyBounded(req: Request, maxBytes: number): Promise<string | null> {
  const reader = req.body?.getReader();
  if (!reader) return "";
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        return null;
      }
      chunks.push(value);
    }
  } catch {
    await reader.cancel().catch(() => {});
    throw new Error("request_body_read_failed");
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(bytes);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) return json({ error: "Server configuration error" }, 500);
  if (!(req.headers.get("content-type") || "").toLowerCase().startsWith("application/json")) {
    return json({ error: "Expected JSON" }, 400);
  }

  let body: { session_token?: unknown; admission_ids?: unknown };
  try {
    const raw = await readRequestBodyBounded(req, 32 * 1024);
    if (raw === null) return json({ error: "Request body too large" }, 413);
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return json({ error: "Invalid JSON body" }, 400);
    body = parsed as { session_token?: unknown; admission_ids?: unknown };
  } catch {
    return json({ error: "Invalid JSON body" }, 400);
  }

  const sessionToken = typeof body.session_token === "string" ? body.session_token.trim() : "";
  const admissionIds = Array.isArray(body.admission_ids)
    ? [...new Set(body.admission_ids.filter((id): id is string =>
        typeof id === "string" && /^\d+$/.test(id.trim()) && Number(id.trim()) > 0
      ).map(id => id.trim()))]
    : [];
  if (!sessionToken || sessionToken.length > 512) return json({ error: "Missing session" }, 401);
  if (!admissionIds.length || admissionIds.length > 100 ||
      admissionIds.some(id => id.length > 19 || !Number.isSafeInteger(Number(id)))) {
    return json({ error: "Provide between 1 and 100 valid admission IDs" }, 400);
  }

  const headers = { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}`, "Content-Type": "application/json" };
  const photos: Record<string, string> = {};
  const unavailable: string[] = [];
  try {
    for (const admissionId of admissionIds) {
      const authResp = await fetch(`${supabaseUrl}/rest/v1/rpc/rpc_authorize_admission_photo_read`, {
        method: "POST", headers,
        body: JSON.stringify({ p_session_token: sessionToken, p_admission_id: admissionId }),
      });
      if (!authResp.ok) {
        console.error("[admission-photo-signed-urls] authorization RPC failed", authResp.status);
        return json({ error: "Photo authorization service unavailable" }, 502);
      }
      const authorization = await authResp.json();
      if (!authorization?.ok || typeof authorization.object_path !== "string" ||
          String(authorization.admission_id) !== admissionId) {
        unavailable.push(admissionId);
        continue;
      }
      const path = authorization.object_path as string;
      const schoolPrefix = `${authorization.school_id}/admissions/${admissionId}`;
      const newPrefix = `${schoolPrefix}/`;
      const legacyPrefix = `${schoolPrefix}-`;
      if ((!path.startsWith(newPrefix) && !path.startsWith(legacyPrefix)) ||
          path.startsWith("/") || path.includes("..") || path.includes(String.fromCharCode(92)) ||
          path.includes("%")) {
        console.error("[admission-photo-signed-urls] rejected invalid authorized object path");
        unavailable.push(admissionId);
        continue;
      }
      const signResp = await fetch(
        `${supabaseUrl}/storage/v1/object/sign/student-photos/${path.split("/").map(encodeURIComponent).join("/")}`,
        { method: "POST", headers, body: JSON.stringify({ expiresIn: 300 }) },
      );
      if (!signResp.ok) { unavailable.push(admissionId); continue; }
      const signed = await signResp.json();
      const signedPath = typeof signed?.signedURL === "string" ? signed.signedURL : "";
      if (!signedPath || !signedPath.startsWith("/")) { unavailable.push(admissionId); continue; }
      photos[admissionId] = signedPath.startsWith("/storage/v1/")
        ? `${supabaseUrl}${signedPath}`
        : `${supabaseUrl}/storage/v1${signedPath}`;
    }
    return json({ ok: true, photos, unavailable });
  } catch (error) {
    console.error("[admission-photo-signed-urls] unexpected error", error);
    return json({ error: "Unable to load admission photos" }, 500);
  }
});

import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, authorization, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  // Upload responses include personal-photo object identifiers; do not cache them.
  "Cache-Control": "private, no-store",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: CORS });

function matchesImageSignature(type: string, bytes: Uint8Array): boolean {
  if (type === "image/jpeg") {
    return bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  }
  if (type === "image/png") {
    return bytes.length >= 8 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
      bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a;
  }
  if (type === "image/webp") {
    return bytes.length >= 12 &&
      String.fromCharCode(...bytes.slice(0, 4)) === "RIFF" &&
      String.fromCharCode(...bytes.slice(8, 12)) === "WEBP";
  }
  return false;
}

async function readRequestBodyBounded(req: Request, maxBytes: number): Promise<Uint8Array | null> {
  const reader = req.body?.getReader();
  if (!reader) return new Uint8Array();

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
  return bytes;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) return json({ error: "Server configuration error" }, 500);

  try {
    // Bound the entire multipart request before parsing it; checking file.size
    // only after formData() would allow oversized bodies to consume memory first.
    const maxRequestBytes = 5 * 1024 * 1024 + 128 * 1024;
    const requestBytes = await readRequestBodyBounded(req, maxRequestBytes);
    if (requestBytes === null) return json({ error: "Request body too large" }, 413);

    const contentType = req.headers.get("content-type");
    if (!contentType?.toLowerCase().startsWith("multipart/form-data;")) {
      return json({ error: "Expected multipart form data" }, 400);
    }
    // Copy into an ArrayBuffer-backed view for Deno's BodyInit typing.
    const requestBuffer = new ArrayBuffer(requestBytes.byteLength);
    new Uint8Array(requestBuffer).set(requestBytes);
    const formRequest = new Request(req.url, {
      method: "POST",
      headers: { "content-type": contentType },
      body: requestBuffer,
    });
    const form = await formRequest.formData();
    const sessionToken = String(form.get("session_token") || "").trim();
    const kind = String(form.get("kind") || "").trim();
    const studentId = String(form.get("student_id") || "").trim();
    const admissionId = String(form.get("admission_id") || "").trim();
    const file = form.get("file");

    if (!sessionToken) return json({ error: "Missing session" }, 401);
    if (!["logo", "cover", "teacher", "student", "admission", "website"].includes(kind)) {
      return json({ error: "Invalid asset type" }, 400);
    }
    if (!(file instanceof File)) return json({ error: "Missing image" }, 400);

    const maxBytes = (kind === "student" || kind === "admission") ? 3 * 1024 * 1024 : 5 * 1024 * 1024;
    if (file.size <= 0 || file.size > maxBytes) {
      return json({
        error: (kind === "student" || kind === "admission")
          ? "Photo exceeds the 3 MB limit"
          : "Image exceeds the 5 MB limit",
      }, 400);
    }
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
      return json({ error: "Unsupported image type" }, 400);
    }
    const imageBytes = new Uint8Array(await file.arrayBuffer());
    if (!matchesImageSignature(file.type, imageBytes)) {
      return json({ error: "Image content does not match its declared type" }, 400);
    }

    const headers = {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
    };

    type UploadSession = {
      teacher_id?: string;
      school_id?: string;
      role?: string;
      expires_at?: string;
    };
    const webSessionUrl = new URL(`${supabaseUrl}/rest/v1/app_web_sessions`);
    webSessionUrl.searchParams.set("session_token", `eq.${sessionToken}`);
    webSessionUrl.searchParams.set("select", "teacher_id,school_id,role,expires_at");
    webSessionUrl.searchParams.set("limit", "1");
    const webSessionResp = await fetch(webSessionUrl, { headers });
    if (!webSessionResp.ok) return json({ error: "Session lookup failed" }, 500);
    const webSessions = await webSessionResp.json();
    const session = webSessions[0] as UploadSession | undefined;
    if (!session || !session.expires_at ||
        !Number.isFinite(new Date(session.expires_at).getTime()) ||
        new Date(session.expires_at).getTime() <= Date.now()) {
      return json({ error: "Session expired" }, 401);
    }

    const teacherUrl = new URL(`${supabaseUrl}/rest/v1/teachers`);
    teacherUrl.searchParams.set("teacher_id", `eq.${String(session.teacher_id || "")}`);
    teacherUrl.searchParams.set("select", "teacher_id,school_id,role,status");
    teacherUrl.searchParams.set("limit", "1");
    const teacherResp = await fetch(teacherUrl, { headers });
    if (!teacherResp.ok) return json({ error: "Teacher lookup failed" }, 500);
    const teachers = await teacherResp.json();
    const teacher = teachers[0];
    if (!teacher || String(teacher.status || "").toLowerCase() !== "active" ||
        teacher.school_id !== session.school_id || teacher.role !== session.role) {
      return json({ error: "Session is not authorized" }, 403);
    }

    const schoolUrl = new URL(`${supabaseUrl}/rest/v1/schools`);
    schoolUrl.searchParams.set("school_id", `eq.${session.school_id}`);
    schoolUrl.searchParams.set("select", "school_id,status");
    schoolUrl.searchParams.set("limit", "1");
    const schoolResp = await fetch(schoolUrl, { headers });
    if (!schoolResp.ok) return json({ error: "School lookup failed" }, 500);
    const schools = await schoolResp.json();
    if (!schools[0] || String(schools[0].status || "").toLowerCase() !== "active") {
      return json({ error: "School is not active" }, 403);
    }

    let authorizedSchoolId = session.school_id;
    if (kind === "student") {
      if (!studentId || studentId.length > 128 || /[\\/\\\\]/.test(studentId) ||
          studentId.includes("..") || /%(2e|2f|5c)/i.test(studentId)) {
        return json({ error: "Invalid student ID" }, 400);
      }
      const authResp = await fetch(`${supabaseUrl}/rest/v1/rpc/rpc_authorize_student_photo_upload`, {
        method: "POST",
        headers: { ...headers, "Content-Type": "application/json" },
        body: JSON.stringify({
          p_session_token: sessionToken,
          p_student_id: studentId,
        }),
      });
      if (!authResp.ok) {
        console.error("[upload-school-asset] student photo authorization RPC failed", authResp.status);
        return json({ error: "Student photo authorization failed" }, 500);
      }
      const authorization = await authResp.json();
      if (!authorization?.ok || authorization.school_id !== session.school_id ||
          authorization.student_id !== studentId) {
        return json({ error: authorization?.error || "Student photo permission denied" }, 403);
      }
      authorizedSchoolId = authorization.school_id;
    }

    if (kind === "admission") {
      if (!/^\d{1,18}$/.test(admissionId)) return json({ error: "Invalid admission ID" }, 400);
      const authResp = await fetch(`${supabaseUrl}/rest/v1/rpc/rpc_authorize_admission_photo_upload`, {
        method: "POST",
        headers: { ...headers, "Content-Type": "application/json" },
        body: JSON.stringify({ p_session_token: sessionToken, p_admission_id: admissionId }),
      });
      if (!authResp.ok) {
        console.error("[upload-school-asset] admission photo authorization RPC failed", authResp.status);
        return json({ error: "Admission photo authorization failed" }, 500);
      }
      const authorization = await authResp.json();
      if (!authorization?.ok || authorization.school_id !== session.school_id || String(authorization.admission_id) !== admissionId) {
        return json({ error: authorization?.error || "Admission photo permission denied" }, 403);
      }
      authorizedSchoolId = authorization.school_id;
    }

    if (kind === "website") {
      // Website Studio media (logo/cover/gallery): the caller must hold the
      // website.manage permission for their own school, verified server-side
      // by the same RPC that gates the Studio itself.
      const authResp = await fetch(`${supabaseUrl}/rest/v1/rpc/rpc_school_website_authorize`, {
        method: "POST",
        headers: { ...headers, "Content-Type": "application/json" },
        body: JSON.stringify({ p_session_token: sessionToken }),
      });
      if (!authResp.ok) {
        console.error("[upload-school-asset] website authorization RPC failed", authResp.status);
        return json({ error: "Website upload authorization failed" }, 500);
      }
      const authorization = await authResp.json();
      if (!authorization?.ok || authorization.authorized !== true ||
          authorization.school_id !== session.school_id) {
        return json({ error: "School Website permission denied" }, 403);
      }
      authorizedSchoolId = authorization.school_id;
    }

    if ((kind === "logo" || kind === "cover") &&
        (typeof session.role !== "string" ||
         !["admin", "super_admin"].includes(session.role))) {
      return json({ error: "Admin access required" }, 403);
    }

    const ext = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
    const bucket = (kind === "student" || kind === "admission") ? "student-photos" : "school-assets";
    const path = kind === "student"
      ? `${authorizedSchoolId}/${studentId}/${crypto.randomUUID()}.${ext}`
      : kind === "admission"
        ? `${authorizedSchoolId}/admissions/${admissionId}/${crypto.randomUUID()}.${ext}`
        : `${authorizedSchoolId}/${kind}/${crypto.randomUUID()}.${ext}`;
    // kind "website" therefore lands under <school_id>/website/, which the
    // draft-save RPC requires for every logo/cover/gallery URL.
    const uploadUrl = `${supabaseUrl}/storage/v1/object/${bucket}/${path}`;
    // Student/admission photos contain personal data: do not instruct browsers or
    // shared caches to retain them for a year. Keep long-lived caching for public
    // school branding assets only. This is defense in depth; bucket privacy is a
    // separate rollout gate and is intentionally not changed here.
    const cacheControl = (kind === "student" || kind === "admission")
      ? "private, no-store"
      : "public, max-age=31536000, immutable";
    const uploadResp = await fetch(uploadUrl, {
      method: "POST",
      headers: {
        ...headers,
        "Content-Type": file.type,
        "Cache-Control": cacheControl,
        "x-upsert": "false",
      },
      body: file,
    });

    if (!uploadResp.ok) {
      const detail = await uploadResp.text().catch(() => "");
      console.error("[upload-school-asset] storage upload failed", uploadResp.status, detail.slice(0, 300));
      return json({ error: "Asset upload failed" }, 502);
    }

    const publicUrl = `${supabaseUrl}/storage/v1/object/public/${bucket}/${path}`;
    return json({ ok: true, url: publicUrl, kind });
  } catch (err) {
    console.error("[upload-school-asset] unexpected error", err);
    return json({ error: "Upload failed" }, 500);
  }
});

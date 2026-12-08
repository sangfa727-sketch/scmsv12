import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const MAX_BODY_BYTES = 16 * 1024;
const RATE_LIMIT_WINDOW_SECONDS = 900;
const MAX_IP_LOGIN_ATTEMPTS = 60;
const MAX_IDENTITY_LOGIN_ATTEMPTS = 10;
const MAX_IP_SIGNUP_ATTEMPTS = 10;
const MAX_EMAIL_SIGNUP_ATTEMPTS = 3;
const MAX_TEACHER_CARD_ATTEMPTS = 5;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200, extraHeaders: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json", ...extraHeaders },
  });
}

async function hmacSha256Hex(value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(SERVICE_ROLE_KEY),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function getTeacherCardIdForChallenge(challenge: string): Promise<string | null> {
  try {
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(challenge.trim()));
    const challengeHash = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
    const query = new URLSearchParams({
      select: "card_id",
      challenge_hash: `eq.${challengeHash}`,
    });
    const resp = await fetch(`${SUPABASE_URL}/rest/v1/teacher_card_login_challenges?${query.toString()}`, {
      headers: {
        "apikey": SERVICE_ROLE_KEY,
        "Authorization": `Bearer ${SERVICE_ROLE_KEY}`,
      },
    });
    if (!resp.ok) return null;
    const rows = await resp.json().catch(() => null);
    const cardId = Array.isArray(rows) ? rows[0]?.card_id : null;
    return typeof cardId === "string"
      && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(cardId)
      ? cardId.toLowerCase()
      : null;
  } catch {
    return null;
  }
}

type RateLimitResult = { allowed: boolean; retryAfterSeconds: number };

async function checkRateLimit(key: string, maxAttempts: number): Promise<RateLimitResult | null> {
  try {
    const keyHash = await hmacSha256Hex(key);
    const resp = await fetch(`${SUPABASE_URL}/rest/v1/rpc/rpc_auth_rate_limit`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "apikey": SERVICE_ROLE_KEY,
        "Authorization": `Bearer ${SERVICE_ROLE_KEY}`,
      },
      body: JSON.stringify({
        p_key_hash: keyHash,
        p_window_seconds: RATE_LIMIT_WINDOW_SECONDS,
        p_max_attempts: maxAttempts,
      }),
    });
    if (!resp.ok) return null;
    const data = await resp.json().catch(() => null);
    if (typeof data?.allowed !== "boolean") return null;
    const retryAfterSeconds = Number(data.retry_after_seconds);
    return {
      allowed: data.allowed,
      retryAfterSeconds: Number.isFinite(retryAfterSeconds)
        ? Math.max(1, Math.ceil(retryAfterSeconds))
        : RATE_LIMIT_WINDOW_SECONDS,
    };
  } catch {
    return null;
  }
}

function rateLimitedResponse(result: RateLimitResult) {
  return json(
    { ok: false, error: "rate_limited", retry_after_seconds: result.retryAfterSeconds },
    429,
    { "Retry-After": String(result.retryAfterSeconds), "Cache-Control": "no-store" },
  );
}

async function readBoundedJson(req: Request): Promise<unknown> {
  const contentType = req.headers.get("content-type")?.split(";")[0].trim().toLowerCase();
  if (contentType !== "application/json") throw new Error("unsupported_content_type");
  const declaredLength = req.headers.get("content-length");
  if (declaredLength && (!/^\d+$/.test(declaredLength) || Number(declaredLength) > MAX_BODY_BYTES)) {
    throw new Error("body_too_large");
  }
  if (!req.body) throw new Error("invalid_json");
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > MAX_BODY_BYTES) {
        await reader.cancel();
        throw new Error("body_too_large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return JSON.parse(new TextDecoder().decode(bytes));
}

function validClientIp(req: Request): string | null {
  // Use only the edge platform's trusted client-IP header. Never trust a
  // caller-supplied X-Forwarded-For value for an abuse-control decision.
  const ip = req.headers.get("cf-connecting-ip")?.trim() ?? "";
  if (!ip || ip.length > 64 || !/^[0-9a-fA-F:.]+$/.test(ip)) return null;
  return ip.toLowerCase();
}

async function applyLimit(key: string, maximum: number): Promise<RateLimitResult | null> {
  return await checkRateLimit(`scms-auth:v1:${key}`, maximum);
}

async function callRpc(name: string, payload: Record<string, unknown>) {
  const resp = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "apikey": SERVICE_ROLE_KEY,
      "Authorization": `Bearer ${SERVICE_ROLE_KEY}`,
    },
    body: JSON.stringify(payload),
  });
  const result = await resp.json().catch(() => null);
  if (!resp.ok || !result || typeof result !== "object") {
    throw new Error("auth_rpc_unavailable");
  }
  return result as Record<string, unknown>;
}

function validText(value: unknown, maxLength: number): value is string {
  return typeof value === "string" && value.trim().length > 0 && value.length <= maxLength;
}

// Passwords are opaque secrets: validate length without trimming or normalizing.
function validSecret(value: unknown, maxLength: number): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= maxLength;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) {
    return json({ ok: false, error: "server_misconfigured" }, 500, { "Cache-Control": "no-store" });
  }

  let body: any;
  try {
    body = await readBoundedJson(req);
  } catch (e) {
    const message = e instanceof Error ? e.message : "";
    if (message === "body_too_large") return json({ ok: false, error: "body_too_large" }, 413);
    if (message === "unsupported_content_type") return json({ ok: false, error: "unsupported_content_type" }, 415);
    return json({ ok: false, error: "invalid_json" }, 400);
  }

  const action = body?.action;
  if (!["teacher_login", "email_login", "email_signup", "teacher_card_start", "teacher_card_login"].includes(action)) {
    return json({ ok: false, error: "invalid_action" }, 400);
  }

  const clientIp = validClientIp(req);
  if (!clientIp) {
    return json({ ok: false, error: "rate_limit_unavailable" }, 503, { "Cache-Control": "no-store" });
  }

  const isSignup = action === "email_signup";
  const ipLimit = await applyLimit(
    `ip:${clientIp}`,
    isSignup ? MAX_IP_SIGNUP_ATTEMPTS : MAX_IP_LOGIN_ATTEMPTS,
  );
  if (!ipLimit) return json({ ok: false, error: "rate_limit_unavailable" }, 503, { "Cache-Control": "no-store" });
  if (!ipLimit.allowed) return rateLimitedResponse(ipLimit);

  let rpcName: string;
  let payload: Record<string, unknown>;
  let identityKey: string;
  let identityLimit: number;
  let secondaryIdentityKey: string | null = null;

  if (action === "teacher_card_start") {
    const cardToken = typeof body?.p_token === "string" ? body.p_token.trim() : "";
    if (cardToken.length < 20 || cardToken.length > 256) {
      return json({ ok: false, error: "invalid_card" }, 400);
    }
    rpcName = "rpc_teacher_card_login_start";
    payload = { p_token: cardToken };
    identityKey = `teacher-card-start:${cardToken}`;
    identityLimit = MAX_TEACHER_CARD_ATTEMPTS;
  } else if (action === "teacher_card_login") {
    const challenge = body?.p_challenge;
    const password = body?.p_password;
    if (typeof challenge !== "string" || !/^[a-f0-9]{64}$/i.test(challenge)
        || !validSecret(password, 1024)) {
      return json({ ok: false, error: "invalid_credentials", message: "Teacher card သို့မဟုတ် password မှားနေပါတယ်" }, 400);
    }
    // Resolve the card identity from the server-stored challenge. Never trust a
    // card ID/token supplied by the browser as a per-card rate-limit key.
    const cardId = await getTeacherCardIdForChallenge(challenge);
    if (!cardId) {
      return json({ ok: false, error: "invalid_credentials", message: "Teacher card သို့မဟုတ် password မှားနေပါတယ်" }, 401, { "Cache-Control": "no-store" });
    }
    rpcName = "rpc_teacher_web_login";
    payload = {
      p_challenge: challenge,
      p_password: password,
      p_device_ua: typeof body?.p_device_ua === "string" ? body.p_device_ua.slice(0, 200) : null,
    };
    identityKey = `teacher-card-login:${cardId}`;
    identityLimit = MAX_TEACHER_CARD_ATTEMPTS;
    secondaryIdentityKey = `teacher-card-challenge:${challenge}`;
  } else if (action === "teacher_login") {
    const loginName = typeof body?.p_login_name === "string" ? body.p_login_name.trim() : "";
    const password = body?.p_password;
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]{2,63}$/.test(loginName) || !validSecret(password, 1024)) {
      return json({ ok: false, error: "invalid_credentials", message: "Login name သို့မဟုတ် password မှားနေပါတယ်" }, 400);
    }
    rpcName = "rpc_teacher_login_by_login_name";
    payload = {
      p_login_name: loginName,
      p_password: password,
      p_device_ua: typeof body?.p_device_ua === "string" ? body.p_device_ua.slice(0, 200) : null,
    };
    identityKey = `login-name:${loginName.toLowerCase()}`;
    identityLimit = MAX_IDENTITY_LOGIN_ATTEMPTS;
  } else if (action === "email_login") {
    const email = typeof body?.p_email === "string" ? body.p_email.trim().toLowerCase() : "";
    const password = body?.p_password;
    if (!validText(email, 254) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !validSecret(password, 1024)) {
      return json({ ok: false, error: "invalid_credentials", message: "Email သို့မဟုတ် password မှားနေပါတယ်" }, 400);
    }
    rpcName = "rpc_email_login";
    payload = {
      p_email: email,
      p_password: password,
      p_device_ua: typeof body?.p_device_ua === "string" ? body.p_device_ua.slice(0, 200) : null,
    };
    identityKey = `email-login:${email}`;
    identityLimit = MAX_IDENTITY_LOGIN_ATTEMPTS;
  } else {
    const email = typeof body?.p_email === "string" ? body.p_email.trim().toLowerCase() : "";
    const password = body?.p_password;
    const teacherName = typeof body?.p_teacher_name === "string" ? body.p_teacher_name.trim() : "";
    const inviteCode = typeof body?.p_invite_code === "string" ? body.p_invite_code.trim().toUpperCase() : "";
    const schoolName = typeof body?.p_new_school_name === "string" ? body.p_new_school_name.trim() : "";
    if (!validText(email, 254) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        || !validSecret(password, 1024) || password.length < 6
        || !validText(teacherName, 120)
        || Boolean(inviteCode) === Boolean(schoolName)
        || (inviteCode && inviteCode.length > 128)
        || (schoolName && schoolName.length > 160)) {
      return json({ ok: false, error: "invalid_signup_payload" }, 400);
    }
    rpcName = "rpc_email_signup";
    payload = {
      p_email: email,
      p_password: password,
      p_teacher_name: teacherName,
      p_device_ua: typeof body?.p_device_ua === "string" ? body.p_device_ua.slice(0, 200) : null,
      p_invite_code: inviteCode || null,
      p_new_school_name: schoolName || null,
    };
    identityKey = `email-signup:${email}`;
    identityLimit = MAX_EMAIL_SIGNUP_ATTEMPTS;
  }

  const identityLimitResult = await applyLimit(identityKey, identityLimit);
  if (!identityLimitResult) {
    return json({ ok: false, error: "rate_limit_unavailable" }, 503, { "Cache-Control": "no-store" });
  }
  if (!identityLimitResult.allowed) return rateLimitedResponse(identityLimitResult);

  if (secondaryIdentityKey) {
    const challengeLimit = await applyLimit(secondaryIdentityKey, MAX_TEACHER_CARD_ATTEMPTS);
    if (!challengeLimit) {
      return json({ ok: false, error: "rate_limit_unavailable" }, 503, { "Cache-Control": "no-store" });
    }
    if (!challengeLimit.allowed) return rateLimitedResponse(challengeLimit);
  }

  try {
    const result = await callRpc(rpcName, payload);
    if ((action === "teacher_login" || action === "email_login") && result.ok !== true) {
      // Do not disclose whether an account exists or is inactive.
      return json({
        ok: false,
        error: "invalid_credentials",
        message: action === "teacher_login"
          ? "Login name သို့မဟုတ် password မှားနေပါတယ်"
          : "Email သို့မဟုတ် password မှားနေပါတယ်",
      }, 401, { "Cache-Control": "no-store" });
    }
    if (action === "email_signup" && result.error === "email_in_use") {
      // Keep the existing-account check from becoming an email enumeration oracle.
      return json({
        ok: false,
        error: "signup_unavailable",
        message: "ဒီအချက်အလက်များဖြင့် account ဖန်တီး၍မရပါ။ Account ရှိပြီးသားဖြစ်ပါက Sign in လုပ်ပါ။",
      }, 400, { "Cache-Control": "no-store" });
    }
    return json(result, result.ok === true ? 200 : 400, { "Cache-Control": "no-store" });
  } catch {
    return json({ ok: false, error: "auth_service_unavailable" }, 502, { "Cache-Control": "no-store" });
  }
});

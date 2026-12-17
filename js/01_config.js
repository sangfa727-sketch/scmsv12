/**
 * SCMS v11 — 01_config.js
 * Multi-tenant config: auto-detected from Telegram WebApp initData OR Capacitor app.
 *
 * Architecture:
 *   Platform A — Telegram WebApp (TWA, current)
 *     Telegram WebApp → initData (telegram_id) → n8n bootstrap webhook
 *     → rpc_bootstrap(school_id, telegram_id) → full school context
 *
 *   Platform B — Native App (Capacitor, future)
 *     Login screen → email/phone → n8n bootstrap webhook
 *     → same rpc_bootstrap → same context (telegram_id optional)
 *
 *   Both:
 *     Supabase direct (read-only, anon key) for live queries
 *     n8n TWA webhook (write operations — save_attendance, etc.)
 */

'use strict';

// ─── HARDCODED BACKEND CONSTANTS ────────────────────────────────────────────
const _SCMS_PRODUCTION_CONFIG = {
  SUPABASE_URL:    'https://rszgbryucqwmrdbsgwbb.supabase.co',
  SUPABASE_ANON:   'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJzemdicnl1Y3F3bXJkYnNnd2JiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA4MjkzNjcsImV4cCI6MjA4NjQwNTM2N30.uN2cpmL48H3ZEJlZADh6b06bwecANo1mzIwPSBZRI5g',
  N8N_WEBHOOK:     'https://stailla.xyz/webhook/scms-twa',
  N8N_BOOTSTRAP:   'https://stailla.xyz/webhook/scms-bootstrap',
  N8N_AI_WEBHOOK:  'https://startlight.app.n8n.cloud/webhook/scms/v12/ai',
  BOT_USERNAME:    'VavidaISBbot',
  GOOGLE_CLIENT_ID: '71086878167-t6q46hrv5j5n46h9nfmeuk8sdoftb5lt.apps.googleusercontent.com',
  GOOGLE_LOGIN_URL: 'https://rszgbryucqwmrdbsgwbb.supabase.co/functions/v1/google-login',
  VERSION: '12.0.0',
};

function _scmsEnvironmentConfig() {
  const mode = window.SCMS_ENV?.mode || 'production';

  // Local development is deliberately backend-disabled. This prevents a
  // developer/test browser from accidentally exercising production data.
  if (mode === 'development') {
    return {
      SUPABASE_URL: '',
      SUPABASE_ANON: '',
      N8N_WEBHOOK: '',
      N8N_BOOTSTRAP: '',
      N8N_AI_WEBHOOK: '',
      BOT_USERNAME: '',
      GOOGLE_CLIENT_ID: '',
      GOOGLE_LOGIN_URL: '',
      VERSION: _SCMS_PRODUCTION_CONFIG.VERSION,
      ENVIRONMENT: mode,
      BACKEND_ENABLED: false,
    };
  }

  if (mode === 'staging') {
    // A staging deployment must inject its own isolated backend config.
    // Never fall back to production here.
    const cfg = window.__SCMS_STAGING_CONFIG__;
    if (!cfg || typeof cfg !== 'object') {
      throw new Error('SCMS staging deployment is missing its isolated backend configuration.');
    }

    const required = ['SUPABASE_URL', 'SUPABASE_ANON', 'N8N_WEBHOOK', 'N8N_BOOTSTRAP'];
    for (const key of required) {
      if (!cfg[key] || typeof cfg[key] !== 'string') {
        throw new Error('SCMS staging configuration is incomplete: ' + key);
      }
    }

    if (cfg.SUPABASE_URL === _SCMS_PRODUCTION_CONFIG.SUPABASE_URL ||
        cfg.N8N_WEBHOOK === _SCMS_PRODUCTION_CONFIG.N8N_WEBHOOK ||
        cfg.N8N_BOOTSTRAP === _SCMS_PRODUCTION_CONFIG.N8N_BOOTSTRAP ||
        cfg.N8N_AI_WEBHOOK === _SCMS_PRODUCTION_CONFIG.N8N_AI_WEBHOOK ||
        cfg.GOOGLE_LOGIN_URL === _SCMS_PRODUCTION_CONFIG.GOOGLE_LOGIN_URL) {
      throw new Error('SCMS staging configuration points to a production backend.');
    }

    return {
      ...cfg,
      VERSION: _SCMS_PRODUCTION_CONFIG.VERSION,
      ENVIRONMENT: mode,
      BACKEND_ENABLED: true,
    };
  }

  return {
    ..._SCMS_PRODUCTION_CONFIG,
    ENVIRONMENT: mode,
    BACKEND_ENABLED: true,
  };
}

const SCMS_CONFIG = _scmsEnvironmentConfig();

// School Website entry points (sidebar + More/settings tile) are hidden for
// now, until publishing is production-ready. Flip this one flag to true to
// show them again; a staging config may override it for testing.
if (typeof SCMS_CONFIG.SCHOOL_WEBSITE_ENABLED !== 'boolean') {
  SCMS_CONFIG.SCHOOL_WEBSITE_ENABLED = false;
}
window.isSchoolWebsiteEnabled = function() {
  return SCMS_CONFIG.SCHOOL_WEBSITE_ENABLED === true;
};

// New landing (Google + email only) is the default. The previous landing
// (Telegram sign-in / register / join / parents) is kept in code behind
// this flag — flip it to false to bring the old landing back.
if (typeof SCMS_CONFIG.NEW_LANDING_ENABLED !== 'boolean') {
  SCMS_CONFIG.NEW_LANDING_ENABLED = true;
}
window.isNewLandingEnabled = function() {
  return SCMS_CONFIG.NEW_LANDING_ENABLED === true;
};

// ─── PLATFORM DETECTION ─────────────────────────────────────────────────────
// Used everywhere we need to know "are we inside Telegram (hide chat/sidebar)
// or running as native/standalone app (show full UI)?"
function _detectPlatform() {
  // 1. Capacitor / Cordova → native app
  if (window.Capacitor && window.Capacitor.isNativePlatform && window.Capacitor.isNativePlatform()) {
    return 'native';
  }
  if (window.cordova) return 'native';

  // 2. Real Telegram WebApp (must have initData, not just SDK loaded)
  const tg = window.Telegram?.WebApp;
  if (tg && (tg.initData || tg.initDataUnsafe?.user)) {
    return 'twa';
  }

  // 3. Standalone PWA (added to home screen) — treat as native
  if (window.matchMedia?.('(display-mode: standalone)').matches ||
      window.navigator.standalone === true) {
    return 'native';
  }

  // 4. Fallback — desktop browser preview
  return 'web';
}

// ─── RUNTIME STATE (populated after bootstrap) ──────────────────────────────
window.APP = {
  // Platform
  platform:     _detectPlatform(),    // 'twa' | 'native' | 'web'

  // Telegram context (TWA only)
  tg:           null,
  tgUser:       null,
  initData:     '',

  // School + teacher context (from rpc_bootstrap)
  school_id:    '',
  school_name:  '',
  teacher_id:   '',
  teacher_name: '',
  teacher_role: '',
  teacher_classes: '',
  is_admin:     false,
  config:       {},
  currentTerm:  null,

  // Local cache (from bootstrap)
  students:     [],
  attendance:   [],
  dailyReports: [],
  homework:     [],
  parentComms:  [],
  incidents:    [],
  timetable:    [],
  subjects:     [],
  terms:        [],
  monthlySummary: [],
  chatMessages: [],   // teacher-to-teacher / staff chat (native only)

  // Supabase client (for reads)
  supabase:     null,

  // Boot state
  ready:        false,
  demo:         false,

  // UI state
  sidebarOpen:  false,
  currentPage:  'students',
};

// ─── HELPERS ─────────────────────────────────────────────────────────────────

/** Is the app currently embedded inside Telegram? */
window.isTWA = function() {
  return window.APP.platform === 'twa';
};

/** Is the app running as a native app (Capacitor / standalone PWA)? */
window.isNative = function() {
  return window.APP.platform === 'native';
};

/**
 * Normalize a URL so accidental trailing slashes or double-slashes don't
 * break the request. e.g.
 *   "https://x.com//webhook/y"  →  "https://x.com/webhook/y"
 *   "https://x.com/webhook/y/"  →  "https://x.com/webhook/y"
 */
function _normUrl(u) {
  if (!u || typeof u !== 'string') return u;
  // Preserve the protocol's "://"
  const m = u.match(/^([a-z]+:\/\/)(.*)$/i);
  if (!m) return u;
  const proto = m[1];
  let rest = m[2];
  // Collapse any "//" runs in the path
  rest = rest.replace(/\/{2,}/g, '/');
  // Drop trailing slash
  rest = rest.replace(/\/+$/, '');
  return proto + rest;
}

// Auto-clean the user-provided URLs so typos don't matter
SCMS_CONFIG.SUPABASE_URL    = _normUrl(SCMS_CONFIG.SUPABASE_URL);
SCMS_CONFIG.N8N_WEBHOOK     = _normUrl(SCMS_CONFIG.N8N_WEBHOOK);
SCMS_CONFIG.N8N_BOOTSTRAP   = _normUrl(SCMS_CONFIG.N8N_BOOTSTRAP);
SCMS_CONFIG.N8N_AI_WEBHOOK  = _normUrl(SCMS_CONFIG.N8N_AI_WEBHOOK);
SCMS_CONFIG.GOOGLE_LOGIN_URL = _normUrl(SCMS_CONFIG.GOOGLE_LOGIN_URL);

/** Post to n8n TWA webhook. Always injects school_id + teacher_id. */
async function twaPost(action, data = {}) {
  const payload = {
    action,
    school_id:  window.APP.school_id,
    teacher_id: window.APP.teacher_id,
    platform:   window.APP.platform,
    data,
  };

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 15000);

  let resp;
  try {
    resp = await fetch(SCMS_CONFIG.N8N_WEBHOOK, {
      method:  'POST',
      headers: { 'Content-Type': 'application/json' },
      body:    JSON.stringify(payload),
      signal:  controller.signal,
    });
  } catch (netErr) {
    if (netErr.name === 'AbortError') {
      throw new Error(`TWA ${action} timed out after 15s — n8n server did not respond. Check the n8n execution log for this webhook.`);
    }
    throw new Error('Network error: ' + (netErr.message || netErr));
  } finally {
    clearTimeout(timeoutId);
  }

  if (!resp.ok) {
    const txt = await resp.text();
    throw new Error(`TWA ${action} failed ${resp.status}: ${txt}`);
  }
  return resp.json().catch(() => ({}));
}

/** Direct Supabase query (read-only, anon key). */
async function sbQuery(table, params = '') {
  const url = `${SCMS_CONFIG.SUPABASE_URL}/rest/v1/${table}?${params}`;
  const resp = await fetch(url, {
    headers: {
      'apikey':        SCMS_CONFIG.SUPABASE_ANON,
      'Authorization': `Bearer ${SCMS_CONFIG.SUPABASE_ANON}`,
    },
  });
  if (!resp.ok) throw new Error(`Supabase ${table} ${resp.status}`);
  return resp.json();
}

/** Build the parent-link deep-link for a freshly added student. */
window.buildParentLinkURL = function(studentId) {
  const bot = SCMS_CONFIG.BOT_USERNAME || 'YourSchoolBot';
  // Backend regex: /^\/start\s+parent_(STU-[A-Z0-9]+)/i
  // → must be `parent_<STU-XXX>` exactly (no "link_" prefix).
  return `https://t.me/${bot}?start=parent_${encodeURIComponent(studentId)}`;
};

// Expose globally
window.SCMS_CONFIG = SCMS_CONFIG;
window.twaPost     = twaPost;
window.sbQuery     = sbQuery;

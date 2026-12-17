/**
 * SCMS v11 — 14_app.js
 * Main application entry point.
 *
 * Boot sequence:
 *   1. Detect platform (twa / native / web)
 *   2. Telegram.WebApp.ready() + expand (TWA only)
 *   3. Extract initData / telegram_id (TWA) OR show login (native, if no session)
 *   4. POST to n8n bootstrap webhook → rpc_bootstrap
 *   5. Populate APP context
 *   6. Init Supabase client (anon, read-only)
 *   7. Render all modules + show/hide platform-specific UI
 *   8. Hide boot screen
 */

'use strict';

/**
 * `initApp()` runs once on first load. It also runs again after the user
 * completes the Telegram-login flow on the landing page (see 00_landing.js
 * which calls `window.bootAfterLogin()`).
 */
async function initApp() {
  const bootStatus = document.getElementById('bootStatus');
  const bootSub    = document.getElementById('bootSub');
  const bootScreen = document.getElementById('bootScreen');
  const errorScreen = document.getElementById('errorScreen');

  function setStatus(msg, sub) {
    if (bootStatus) bootStatus.textContent = msg;
    if (sub && bootSub) bootSub.textContent = sub;
  }

  function showError(title, msg) {
    const titleEl = document.getElementById('errorTitle');
    const msgEl   = document.getElementById('errorMsg');
    if (titleEl) titleEl.textContent = title;
    if (msgEl) {
      // Use whitespace-pre-wrap so newlines render. Also escape HTML.
      msgEl.style.whiteSpace = 'pre-wrap';
      msgEl.style.textAlign = 'left';
      msgEl.style.fontSize = '13px';
      msgEl.style.lineHeight = '1.5';
      msgEl.textContent = msg;
    }
    if (bootScreen) bootScreen.style.display = 'none';
    if (errorScreen) errorScreen.style.display = 'flex';
  }

  try {
    // ── Step 1: Apply platform-specific class to body ────────────────────
    document.documentElement.setAttribute('data-platform', window.APP.platform);

    setStatus(
      window.APP.platform === 'twa' ? t('boot.openingTg') :
      window.APP.platform === 'native' ? t('boot.starting') :
      t('boot.preview'),
      t('boot.title')
    );

    // ── Step 2: Telegram WebApp init (TWA only) ──────────────────────────
    if (window.APP.platform === 'twa') {
      const tg = window.Telegram?.WebApp;
      if (tg) {
        tg.ready();
        tg.expand();
        tg.enableClosingConfirmation();
        window.APP.tg       = tg;
        window.APP.initData = tg.initData || '';
        window.APP.tgUser   = tg.initDataUnsafe?.user || null;

        // Apply Telegram theme colors
        if (window.SCMSTheme?.syncExternal) {
          window.SCMSTheme.syncExternal(tg.colorScheme);
        }
        if (tg.themeParams?.bg_color) {
          document.documentElement.style.setProperty('--tg-bg', tg.themeParams.bg_color);
        }
      }
    }

    const tgUser = window.APP.tgUser;
    let telegram_id = tgUser ? String(tgUser.id) : null;

    // ── Step 2b: Landing-page gate (native / web only) ───────────────────
    // If we're not inside Telegram AND we have no saved session, show the
    // landing screen and let the user sign in.
    let webSession = null;
    if (!isTWA() && SCMS_CONFIG.BACKEND_ENABLED !== false &&
        typeof window.handleTeacherCardQuery === 'function') {
      const teacherCardHandled = await window.handleTeacherCardQuery();
      if (teacherCardHandled) {
        // Hide the boot screen only after the teacher-card PIN modal exists.
        // On a gateway/network failure, handleTeacherCardQuery renders the
        // landing screen inside bootScreen; hiding it here would leave the
        // user stuck on an empty/connecting startup state.
        if (document.getElementById('teacherCardLoginModal')) {
          if (bootScreen) bootScreen.style.display = 'none';
        } else if (!document.querySelector('#bootScreen .landing-shell') &&
                   typeof window.renderLanding === 'function') {
          window.renderLanding();
        }
        return;
      }
    }
    if (!isTWA() && SCMS_CONFIG.BACKEND_ENABLED !== false) {
      const saved = (typeof getSavedSession === 'function') ? getSavedSession() : null;
      if (saved && saved.telegram_id && isTWA()) {
        // Legacy Telegram sessions are only valid inside Telegram. On the
        // normal web app, do not route boot through n8n just because an old
        // Telegram session remains in storage; that can trap VPN-off users
        // behind the legacy n8n network path. Use the web-session/login flow.
        telegram_id = String(saved.telegram_id);
        window.APP.savedSession = saved;
      } else if (typeof verifyWebSession === 'function') {
        // Try web session next (v11.6+)
        try {
          webSession = await verifyWebSession();
        } catch (e) {
          console.error('[boot] web session verify failed:', e);
          showError(t('err.connFailed'), (e?.message || t('err.sessionVerify')) + '\n\n' + t('err.retryHint'));
          return;
        }
        if (webSession && webSession.session_token) {
          // Use the teacher_id directly — no Telegram needed
          window.APP.webSession = webSession;
          window.APP.teacher_id = webSession.teacher_id;
          window.APP.teacher_name = webSession.teacher_name;
          window.APP.school_id = webSession.school_id;
          window.APP.role = webSession.role;

          // A persisted first-login session must complete the mandatory
          // password change before bootstrap can expose school data or permissions.
          if (webSession.must_change_password) {
            if (typeof window.openChangePasswordModal === 'function') {
              window.openChangePasswordModal({ first_time: true });
            } else {
              showError(
                t('pw.titleFirst'),
                'A password change is required before accessing the school workspace. Please reload and try again.'
              );
            }
            return;
          }
        } else if (typeof shouldShowLanding === 'function' && shouldShowLanding()) {
          // No session anywhere — show landing
          if (typeof renderLanding === 'function') renderLanding();
          return;
        }
      } else if (typeof shouldShowLanding === 'function' && shouldShowLanding()) {
        if (typeof renderLanding === 'function') renderLanding();
        return;
      }
    }

    // ── Step 3: Bootstrap via n8n ────────────────────────────────────────
    setStatus(t('boot.auth'), telegram_id ? t('boot.user', { name: tgUser?.first_name || '' }) : t('msg.loading'));

    let bootstrapData = null;
    let bootstrapError = null;

    if (telegram_id && SCMS_CONFIG.N8N_BOOTSTRAP && !SCMS_CONFIG.N8N_BOOTSTRAP.includes('your-n8n')) {
      try {
        bootstrapData = await API.bootstrap(telegram_id);
      } catch (e) {
        bootstrapError = e;
        console.error('[boot] bootstrap fetch failed:', e);
        console.error('[boot] URL was:', SCMS_CONFIG.N8N_BOOTSTRAP);
      }
    } else if (webSession && SCMS_CONFIG.N8N_BOOTSTRAP && !SCMS_CONFIG.N8N_BOOTSTRAP.includes('your-n8n')) {
      // Web-session bootstrap — single RPC, then fetch lists from Supabase
      try {
        const webData = await API.bootstrapByTeacher(webSession.teacher_id, webSession.session_token);
        // Adapt the web RPC's flat shape into the Telegram bootstrap shape.
        bootstrapData = {
          ok:           true,
          auth_mode:    'web',
          schoolConfig: {
            school_id:   webData.school_id,
            school_name: webData.school_name,
            school_logo: webData.school_config?.school_logo || '',
            school_cover: webData.school_config?.school_cover || '',
          },
          user: {
            teacher_id:   webData.teacher_id,
            teacher_name: webData.teacher_name,
            role:         webData.teacher_role || (webData.is_admin ? 'admin' : 'teacher'),
            classes:      Array.isArray(webData.classes) ? webData.classes.join(',') : '',
            telegram_id:  webData.telegram_id || null,
            photo_url:    webData.teacher_photo_url || '',
            ui_prefs:     webData.ui_prefs || {},
            assigned_classes: Array.isArray(webData.assigned_classes) ? webData.assigned_classes : [],
            assigned_subjects: Array.isArray(webData.assigned_subjects) ? webData.assigned_subjects : [],
            permissions:  Array.isArray(webData.permissions) ? webData.permissions : [],
          },
          config:        webData.school_config || {},
          // The lists below will be filled by a follow-up fetch
          students:      [],
          attendance:    [],
          dailyReports:  [],
          homework:      [],
          parentComms:   [],
          incidents:     [],
          timetable:     [],
        };
      } catch (e) {
        bootstrapError = e;
        console.error('[boot] web bootstrap failed:', e);
      }
    }

    if (!bootstrapData && !telegram_id) {
      console.warn('No Telegram context. Running in preview mode.');
      bootstrapData = _demoBootstrap();
      window.APP.demo = true;
    } else if (!bootstrapData) {
      // Build a detailed, debuggable error message
      const errParts = [t('err.serverUnreachable')];
      if (bootstrapError) {
        errParts.push('');
        errParts.push(t('err.technicalDetails'));
        errParts.push('• URL: ' + SCMS_CONFIG.N8N_BOOTSTRAP);
        errParts.push('• Error: ' + (bootstrapError.message || String(bootstrapError)));
        if (bootstrapError.message?.includes('Failed to fetch')) {
          errParts.push('');
          errParts.push(t('err.likelyCause'));
        }
      }
      showError(t('err.connFailed'), errParts.join('\n'));
      return;
    }

    if (!bootstrapData.ok) {
      showError(t('err.authFailed'), bootstrapData.error || t('err.notRegistered'));
      return;
    }

    // ── Step 4: Populate APP context ─────────────────────────────────────
    setStatus(t('boot.loadingSchool'), bootstrapData.schoolConfig?.school_name || '');

    const sc = bootstrapData.schoolConfig || {};
    const u  = bootstrapData.user || {};

    window.APP.school_id      = sc.school_id || '';
    window.APP.school_name    = sc.school_name || 'SCMS';
    window.APP.school_logo    = sc.school_logo || (bootstrapData.config && bootstrapData.config.school_logo) || '';
    window.APP.school_cover   = sc.school_cover || (bootstrapData.config && bootstrapData.config.school_cover) || '';
    window.APP.teacher_photo_url = u.photo_url || '';
    window.APP.ui_prefs       = u.ui_prefs || {};
    window.APP.teacher_id     = u.teacher_id || '';
    window.APP.teacher_name   = u.teacher_name || tgUser?.first_name || '';
    window.APP.teacher_role   = u.role || '';
    window.APP.teacher_classes = u.classes || '';
    window.APP.assigned_classes = Array.isArray(u.assigned_classes) ? u.assigned_classes : [];
    window.APP.assigned_subjects = Array.isArray(u.assigned_subjects) ? u.assigned_subjects : [];
    window.APP.billing_classes = Array.isArray(u.billing_classes) ? u.billing_classes : [];
    window.APP.permissions    = Array.isArray(u.permissions) ? u.permissions : (Array.isArray(bootstrapData.permissions) ? bootstrapData.permissions : []);
    window.APP.is_admin       = ['admin', 'super_admin', 'Admin', 'Principal', 'HT'].includes(String(u.role || ''));
    if (bootstrapData.auth_mode === 'web' && Array.isArray(webSession?.permissions)) {
      window.APP.permissions = webSession.permissions;
    }
    window.APP.telegram_id    = u.telegram_id || telegram_id || null;
    window.APP.config         = bootstrapData.config || {};
    window.APP.currentTerm    = bootstrapData.currentTerm || null;

    // Central state boundary: keep session/tenant identity in APPStore while
    // preserving window.APP as the compatibility surface during migration.
    if (window.APPStore) {
      window.APPStore.patch('session', {
        ready: true,
        sessionToken: webSession?.session_token || window.APP.webSession?.session_token || null,
        authMode: bootstrapData.auth_mode || (window.APP.platform === 'twa' ? 'twa' : null),
      });
      window.APPStore.patch('tenant', {
        schoolId: window.APP.school_id,
        teacherId: window.APP.teacher_id,
        role: window.APP.teacher_role,
        isAdmin: !!window.APP.is_admin,
      });
      window.APPStore.patch('ui', { currentPage: 'dashboard' });
    }

    window.APP.students       = bootstrapData.students       || [];
    if (window.APP.students.length && typeof API?.signStudentPhotoUrls === 'function') {
      window.APP.students = await API.signStudentPhotoUrls(window.APP.students);
    }
    window.APP.attendance     = bootstrapData.attendance     || [];
    window.APP.dailyReports   = bootstrapData.dailyReports   || [];
    window.APP.homework       = bootstrapData.homework       || [];
    window.APP.parentComms    = bootstrapData.parentComms    || [];
    window.APP.incidents      = bootstrapData.incidents      || [];
    window.APP.timetable      = bootstrapData.timetable      || [];
    window.APP.subjects       = bootstrapData.subjects       || [];
    window.APP.terms          = bootstrapData.terms          || [];
    window.APP.monthlySummary = bootstrapData.monthlySummary || [];

    window.APP.ready = true;

    // ── Step 4b: Web-session lists are now lazy-loaded ─────────────────────
    // Keep boot limited to identity/config. Dashboard and page navigation
    // request only the data they actually need through SCMSDataLoader.
    if (bootstrapData.auth_mode === 'web') {
      console.log('[boot] web-mode: list RPC fan-out deferred to page/dashboard loaders');
    }

    // ── Step 5: Init Supabase client ─────────────────────────────────────
    if (window.supabase && SCMS_CONFIG.SUPABASE_URL && SCMS_CONFIG.SUPABASE_ANON &&
        !SCMS_CONFIG.SUPABASE_ANON.includes('PLACEHOLDER')) {
      window.APP.supabase = window.supabase.createClient(
        SCMS_CONFIG.SUPABASE_URL,
        SCMS_CONFIG.SUPABASE_ANON
      );
    }

    // ── Step 6: Update header UI ─────────────────────────────────────────
    document.getElementById('schoolName').textContent = window.APP.school_name;
    document.getElementById('userName').textContent   = window.APP.teacher_name;
    document.getElementById('userRole').textContent   = window.APP.teacher_role || '—';
    document.getElementById('connDot').classList.add('online');

    // ── Step 7: Establish the landing page before rendering the sidebar.
    // Sidebar active-state is derived from APP.currentPage, so the initial
    // value must be dashboard before renderSidebar() runs.
    window.APP.currentPage = 'dashboard';
    if (window.APPStore) window.APPStore.set('ui.currentPage', 'dashboard');

    // ── Step 8: Render modules ───────────────────────────────────────────
    setStatus(t('boot.building'), '');

    if (window.APP.platform === 'web') {
      // Web boot renders only the landing dashboard. Other data-heavy pages
      // are rendered after their page-specific loader completes.
      if (typeof renderDashboard === 'function') void renderDashboard();
    } else {
      if (typeof renderDashboard  === 'function') renderDashboard();
      if (typeof renderStudents   === 'function') renderStudents();
      if (typeof renderAttendance === 'function') renderAttendance();
      if (typeof renderDaily      === 'function') renderDaily();
      if (typeof renderHomework   === 'function') renderHomework();
      if (typeof renderComms      === 'function') renderComms();
      if (typeof renderIncidents  === 'function') renderIncidents();
      if (typeof renderTimetable  === 'function') renderTimetable();
      if (typeof renderSummary    === 'function') renderSummary();
      if (typeof renderGrades     === 'function') renderGrades();
      if (typeof renderBilling    === 'function') renderBilling();
      if (typeof renderAdmissions === 'function') renderAdmissions();
      if (typeof renderMore       === 'function') renderMore();
    }
    if (typeof renderSidebar    === 'function') renderSidebar();
    if (typeof _applyLogoToHeader === 'function') _applyLogoToHeader();
    // Chat is rendered lazily when user opens it

    // Tab bar + FAB + Refresh + Burger
    _initTabBar();
    _initFab();
    _initBurger();
    _initBackdrops();

    // Refresh button
    document.getElementById('btnRefresh').addEventListener('click', async () => {
      showToast(t('toast.refreshing'));
      try {
        await (window.APP.platform === 'web' && typeof API.refreshAllData === 'function' ? API.refreshAllData() : API.refreshAll());
        if (window.APP.platform === 'web' && typeof window.refreshDashboardData === 'function') {
          await window.refreshDashboardData();
        }
        if (typeof renderSidebar === 'function') renderSidebar();
        if (typeof window.refreshDashboardNotifications === 'function') {
          void window.refreshDashboardNotifications();
        }
        if (typeof renderStudents  === 'function') renderStudents();
        if (typeof renderAttendance === 'function') renderAttendance();
        if (typeof renderDaily     === 'function') renderDaily();
        if (typeof renderHomework  === 'function') renderHomework();
        showToast(t('toast.updated'));
      } catch (e) {
        showToast(t('toast.refreshFailed'));
      }
    });

    // ── Step 9: Hide boot screen ─────────────────────────────────────────
    setTimeout(() => {
      if (bootScreen) {
        bootScreen.classList.add('fade-out');
        setTimeout(() => { bootScreen.style.display = 'none'; }, 350);
      }
      // First-launch coachmark tour (runs once for new users)
      if (typeof maybeStartTour === 'function') maybeStartTour();
    }, 400);
// ── Step 9: Show dashboard as landing page ──────────────────────────
    window.APP.currentPage = 'dashboard';
    if (typeof goToPage === 'function') goToPage('dashboard');
    // Online/offline detection
    window.addEventListener('online',  () => {
      document.getElementById('offlineBanner').style.display = 'none';
      document.getElementById('connDot').classList.add('online');
    });
    window.addEventListener('offline', () => {
      document.getElementById('offlineBanner').style.display = 'flex';
      document.getElementById('connDot').classList.remove('online');
    });

    if (!navigator.onLine) {
      document.getElementById('offlineBanner').style.display = 'flex';
    }

  } catch (err) {
    console.error('App init error:', err);
    showError(t('err.startup'), err.message || t('err.unknown'));
  }
}

// Initial app bootstrap is invoked at the end of this file, after all registries initialize.

// Exposed so 00_landing.js can re-run boot after Telegram login completes
window.bootAfterLogin = function () {
  // Reset error/boot UI back to spinner state
  const boot = document.getElementById('bootScreen');
  if (boot) {
    boot.style.display = 'flex';
    boot.innerHTML = `
      <div class="boot-inner">
        <div class="boot-logo">
          <span class="boot-logo-mark">S</span>
          <span class="boot-logo-text">CMS</span>
        </div>
        <div class="boot-spinner"><div class="spin-ring"></div></div>
        <div class="boot-status" id="bootStatus">${t('boot.signingIn')}</div>
        <div class="boot-sub" id="bootSub">${t('boot.loadingYourSchool')}</div>
      </div>`;
  }
  initApp();
};

// Exposed so the More menu can offer a "Sign out" option
window.signOut = function () {
  // Revoke the server-side web session before clearing its local token. The
  // webLogout path calls rpc_web_logout with this exact session token and
  // performs the reload after the request settles. Keep legacy Telegram
  // sign-out on its existing local-session path.
  const webSession = typeof getWebSession === 'function' ? getWebSession() : null;
  if (webSession?.session_token && typeof window.webLogout === 'function') {
    void window.webLogout();
    return;
  }

  if (typeof clearSavedSession === 'function') clearSavedSession();
  if (typeof clearWebSession === 'function') clearWebSession();
  if (window.APPStore) window.APPStore.reset();
  window.location.reload();
};

    

// ─── PAGE NAVIGATION ────────────────────────────────────────────────────────

const PAGE_PERMISSION = Object.freeze({
  dashboard: 'dashboard.view',
  students: 'students.view',
  attend: 'attendance.view',
  daily: 'daily_report.view',
  hw: 'homework.view',
  grades: 'assessment.view',
  billing: 'billing.view',
  admissions: 'admissions.view',
  library: 'library.view',
  transport: 'transport.view',
  leave: 'leave.view',
  insights: 'students.view',
  incidents: 'incident.view',
  parents: 'communication.view',
  timetable: 'timetable.view',
  summary: 'report_card.view',
});

// These are navigation utilities, not data modules. Every data page must be mapped.
const PAGE_ACCESS_EXEMPT = new Set(['more', 'chat']);

function _pageAccessAllowed(pageId) {
  if (typeof pageId !== 'string' || !pageId.trim()) return false;
  const A = window.APP || {};
  const isMapped = Object.prototype.hasOwnProperty.call(PAGE_PERMISSION, pageId);
  if (!isMapped && !PAGE_ACCESS_EXEMPT.has(pageId) && pageId !== 'website') return false;

  if (PAGE_ACCESS_EXEMPT.has(pageId)) return true;
  if (pageId === 'website') {
    if (typeof window.isSchoolWebsiteEnabled !== 'function' || !window.isSchoolWebsiteEnabled()) return false;
    if (A.platform !== 'web' || A.is_admin) return true;
    const role = String(A.teacher_role || A.role || '').trim().toLowerCase().replace(/[ -]+/g, '_');
    return ['owner', 'school_owner', 'admin', 'super_admin'].includes(role) ||
      (Array.isArray(A.permissions) && A.permissions.includes('website.manage'));
  }
  if (A.platform !== 'web' || A.is_admin) return true;

  const permissions = Array.isArray(A.permissions) ? A.permissions : [];
  if (pageId === 'billing') return permissions.includes('billing.view') || permissions.includes('billing.class.view');
  return permissions.includes(PAGE_PERMISSION[pageId]);
}

window.canAccessPage = _pageAccessAllowed;

// UI affordances are convenience only; server-side RPC authorization remains authoritative.
window.hasWebPermission = function(permissionKey) {
  const A = window.APP || {};
  if (A.platform !== 'web' || A.is_admin) return true;
  return Array.isArray(A.permissions) && A.permissions.includes(permissionKey);
};

window.goToPage = function(pageId) {
  if (!pageId) return;
  if (!_pageAccessAllowed(pageId)) {
    if (typeof showToast === 'function') showToast('Permission denied');
    return;
  }
  const currentPage = window.APP.currentPage;

  // Ignore accidental double taps on the already-visible page.
  if (currentPage === pageId) {
    if (typeof _updateFabForPage === 'function') _updateFabForPage(pageId);
    if (typeof closeSidebar === 'function') closeSidebar();
    return;
  }

  // A Dashboard handoff is valid only on its intended destination page.
  // If the user navigates somewhere else first, discard the stale highlight
  // so it cannot reappear when they later return.
  const dashboardContextPages = {
    attend: 'attendance',
    students: 'student',
    hw: 'homework',
    incidents: 'incident'
  };
  if (window.APP?.dashboardContext &&
      dashboardContextPages[pageId] !== window.APP.dashboardContext.type) {
    window.clearDashboardContext?.();
  }

  // Leaving Chat must always restore the global SCMS chrome, regardless of
  // whether the user used the Chat Exit control or another navigation path.
  if (currentPage === 'chat' && pageId !== 'chat') {
    if (typeof stopChatPolling === 'function') stopChatPolling();
    if (typeof _exitChatWorkspace === 'function') _exitChatWorkspace();
  }

  // Close the native sidebar immediately after selection so navigation feels
  // like one continuous interaction instead of two competing animations.
  if (typeof closeSidebar === 'function') closeSidebar();

  const tabs  = document.querySelectorAll('.tab-btn');
  const pages = document.querySelectorAll('.page');

  tabs.forEach(t => t.classList.toggle('active', t.dataset.page === pageId));

  // Let the browser paint the active-state change before running the page
  // render hook. This removes the small "stuck" feeling on slower devices.
  window.requestAnimationFrame(() => {
    pages.forEach(p => p.classList.toggle('active', p.id === `page-${pageId}`));
    window.APP.currentPage = pageId;
  if (window.APPStore) window.APPStore.set('ui.currentPage', pageId);

    if (typeof _updateFabForPage === 'function') _updateFabForPage(pageId);

    // Lazy renders / per-page hooks. Data-heavy web pages wait for their
  // page-specific loader; concurrent callers share the same in-flight Promise.
  const renderPage = () => {
    if (pageId === 'chat') {
      if (typeof renderChat === 'function') renderChat();
      if (typeof startChatPolling === 'function') startChatPolling();
      return;
    }
    if (pageId === 'more' && typeof renderMore === 'function') return renderMore();
    if (pageId === 'billing' && typeof renderBilling === 'function') return renderBilling();
    if (pageId === 'admissions' && typeof renderAdmissions === 'function') return renderAdmissions();
    if (pageId === 'library' && typeof renderLibrary === 'function') return renderLibrary();
    if (pageId === 'transport' && typeof renderTransport === 'function') return renderTransport();
    if (pageId === 'grades' && typeof renderGrades === 'function') return renderGrades();
    if (pageId === 'dashboard' && typeof renderDashboard === 'function') return renderDashboard();
    if (pageId === 'leave' && typeof renderLeaveRequests === 'function') return renderLeaveRequests();
    if (pageId === 'students' && typeof renderStudents === 'function') return renderStudents();
    if (pageId === 'attend' && typeof renderAttendance === 'function') return renderAttendance();
    if (pageId === 'daily' && typeof renderDaily === 'function') return renderDaily();
    if (pageId === 'hw' && typeof renderHomework === 'function') return renderHomework();
    if (pageId === 'parents' && typeof renderComms === 'function') return renderComms();
    if (pageId === 'incidents' && typeof renderIncidents === 'function') return renderIncidents();
    if (pageId === 'timetable' && typeof renderTimetable === 'function') return renderTimetable();
    if (pageId === 'summary' && typeof renderSummary === 'function') return renderSummary();
    if (pageId === 'insights' && typeof renderInsights === 'function') return renderInsights();
  };
  const loadAndRender = async () => {
    try {
      if (window.APP.platform === 'web' && window.SCMSDataLoader) {
        await window.SCMSDataLoader.ensurePageData(pageId);
      }
      await renderPage();
    } catch (e) {
      console.warn('[navigation] page load failed:', e);
    }
  };
  void loadAndRender();

  // Dashboard → detail handoff: show the selected item after the destination
  // page has been activated/rendered. A couple of frame retries cover pages
  // whose list renderer paints asynchronously after navigation.
  if (typeof _applyDashboardContext === 'function') {
    _applyDashboardContext(pageId);
    let contextRetries = 0;
    const retryDashboardContext = () => {
      if (window.APP?.currentPage !== pageId || !window.APP?.dashboardContext) return;
      const target = document.querySelector('.dashboard-context-highlight');
      if (target || contextRetries >= 4) return;
      contextRetries += 1;
      window.requestAnimationFrame(retryDashboardContext);
      _applyDashboardContext(pageId);
    };
    window.requestAnimationFrame(retryDashboardContext);
  }
  
  // Update sidebar highlight
  document.querySelectorAll('.sidebar-item').forEach(b =>
    b.classList.toggle('active', b.dataset.page === pageId));

  // Scroll content to top
  document.getElementById('pages')?.scrollTo({ top: 0, behavior: 'smooth' });

    if (window.APP.tg?.HapticFeedback) {
      window.APP.tg.HapticFeedback.selectionChanged();
    }
  });
};


// Dynamic module renderers use t(...) at render time, so static DOM i18n alone
// is not enough after a language switch. Repaint the active page from its
// existing APP/cache state and refresh the sidebar/FAB labels without forcing
// a full app reload.
if (!window._i18nPageRefreshBound) {
  window._i18nPageRefreshBound = true;
  window.addEventListener('languageChanged', () => {
    const pageId = window.APP?.currentPage;
    const renderers = {
      dashboard: window.renderDashboard,
      students: window.renderStudents,
      attend: window.renderAttendance,
      daily: window.renderDaily,
      hw: window.renderHomework,
      parents: window.renderComms,
      incidents: window.renderIncidents,
      timetable: window.renderTimetable,
      summary: window.renderSummary,
      insights: window.renderInsights,
      grades: window.renderGrades,
      billing: window.renderBilling,
      admissions: window.renderAdmissions,
      library: window.renderLibrary,
      transport: window.renderTransport,
      leave: window.renderLeaveRequests,
      more: window.renderMore,
    };
    const render = renderers[pageId];
    if (typeof render === 'function') {
      try {
        void render();
      } catch (e) {
        console.warn('[i18n] active page refresh failed:', e);
      }
    }
    if (typeof window.renderSidebar === 'function') window.renderSidebar();
    if (typeof window._updateFabForPage === 'function') window._updateFabForPage(pageId);
  });
}

function _applyDashboardContext(pageId) {
  const ctx = window.APP?.dashboardContext;
  document.querySelectorAll('.dashboard-context-highlight').forEach(el => el.classList.remove('dashboard-context-highlight'));
  if (!ctx) return;

  const allowed = {
    attend: 'attendance',
    students: 'student',
    hw: 'homework',
    incidents: 'incident'
  };
  if (allowed[pageId] !== ctx.type) return;

  const page = document.getElementById('page-' + pageId);
  if (!page) return;

  requestAnimationFrame(() => {
    let target = null;
    if (ctx.type === 'attendance' && ctx.className) {
      target = page.querySelector('#attendClassChips [data-class="' + CSS.escape(ctx.className) + '"]');
      if (target) target.click();
    } else if (ctx.type === 'student' && ctx.studentId) {
      target = page.querySelector('.stu-card[data-student-id="' + CSS.escape(ctx.studentId) + '"]');
    } else if (ctx.type === 'homework') {
      target = ctx.id ? page.querySelector('.list-card[data-hw-id="' + CSS.escape(ctx.id) + '"]') : null;
      if (!target && ctx.className) target = [...page.querySelectorAll('#hwList .list-card')].find(el => el.dataset.class === ctx.className && (!ctx.date || el.dataset.date === ctx.date));
    } else if (ctx.type === 'incident') {
      target = ctx.incidentId ? page.querySelector('.list-card[data-incident-id="' + CSS.escape(ctx.incidentId) + '"]') : null;
      if (!target && ctx.studentId) target = [...page.querySelectorAll('#incidentList .list-card')].find(el => el.dataset.studentId === ctx.studentId);
    }
    if (target) {
      target.classList.add('dashboard-context-highlight');
    }
  });
}

window.clearDashboardContext = function() {
  delete window.APP.dashboardContext;
  document.querySelectorAll('.dashboard-context-highlight').forEach(el => {
    el.classList.add('dashboard-context-fade');
    window.setTimeout(() => el.classList.remove('dashboard-context-highlight', 'dashboard-context-fade'), 340);
  });
};

// Dashboard context is a one-interaction hint: once the user clicks/taps
// anywhere on the destination page, the handoff indicator disappears.
// isTrusted keeps the automatic attendance chip selection from clearing it.
if (!window._dashboardContextInteractionBound) {
  window._dashboardContextInteractionBound = true;
  const dismissDashboardContextOnInteraction = (event) => {
    if (!event.isTrusted || !window.APP?.dashboardContext) return;
    // The handoff is intentionally dismissed by the first real user
    // interaction anywhere after the destination page is reached. Do not
    // require the event target to be inside .page.active: sidebar/tab
    // controls live outside the page container and must also dismiss it.
    window.clearDashboardContext();
  };
  // Use window-level capture listeners so the dismissal survives page containers,
  // sidebar/tab overlays, and controls that may stop propagation lower in the DOM.
  window.addEventListener('pointerdown', dismissDashboardContextOnInteraction, true);
  window.addEventListener('click', dismissDashboardContextOnInteraction, true);
  document.addEventListener('keydown', (event) => {
    if (!event.isTrusted || !window.APP?.dashboardContext) return;
    if (!['Enter', ' '].includes(event.key)) return;
    const activePage = event.target?.closest?.('.page.active');
    if (!activePage) return;
    window.clearDashboardContext();
  }, true);
}

// ─── LANGUAGE SWITCH → re-render JS-generated text ──────────────────────────
// Static [data-i18n] nodes are handled by I18N.apply(); everything built in JS
// with t() has to be rebuilt, so re-render the landing screen / sidebar / the
// pages that are already on screen.
window.addEventListener('languageChanged', () => {
  const boot = document.getElementById('bootScreen');
  if (boot && boot.style.display !== 'none' && boot.querySelector('.landing-shell')) {
    if (typeof renderLanding === 'function') renderLanding();
    window._i18nRenderPromise = Promise.resolve();
    return;
  }
  if (!window.APP || !Array.isArray(window.APP.students)) {
    window._i18nRenderPromise = Promise.resolve();
    return;
  }

  const safe = (fn) => {
    try {
      return typeof fn === 'function' ? fn() : null;
    } catch (e) {
      console.warn('[i18n] re-render failed', e);
      return null;
    }
  };

  // Keep the language change atomic from the user's point of view. Render
  // synchronously where possible, and let the transition wait for any async
  // renderer that genuinely needs data.
  const jobs = [];
  const sidebar = safe(window.renderSidebar);
  if (sidebar?.then) jobs.push(sidebar);

  [ 'renderStudents', 'renderAttendance', 'renderDaily', 'renderHomework',
    'renderComms', 'renderIncidents', 'renderTimetable', 'renderSummary' ]
    .forEach(name => {
      const job = safe(window[name]);
      if (job?.then) jobs.push(job);
    });

  // Only the currently visible lazy page needs a language repaint.
  const lazy = { more: 'renderMore', billing: 'renderBilling', admissions: 'renderAdmissions',
                 library: 'renderLibrary', transport: 'renderTransport', grades: 'renderGrades',
                 chat: 'renderChat', dashboard: 'renderDashboard', leave: 'renderLeaveRequests' };
  const fn = lazy[window.APP.currentPage];
  if (fn) {
    const job = safe(window[fn]);
    if (job?.then) jobs.push(job);
  }
  window._i18nRenderPromise = Promise.all(jobs);
});

// ─── TAB BAR ────────────────────────────────────────────────────────────────

function _initTabBar() {
  document.querySelectorAll('.tab-btn').forEach(tab => {
    tab.addEventListener('click', () => goToPage(tab.dataset.page));
  });
}

// ─── BURGER MENU (native only) ──────────────────────────────────────────────

function _initBurger() {
  const burger = document.getElementById('btnBurger');
  if (!burger) return;
  burger.addEventListener('click', () => toggleSidebar());
}

function _initBackdrops() {
  document.getElementById('sidebarBackdrop')?.addEventListener('click', () => closeSidebar());
}

// ─── FAB ────────────────────────────────────────────────────────────────────
// FAB only appears on pages where a "primary new action" makes sense.
// Pages that already have their own dedicated CTA, or where adding doesn't
// apply, don't get a FAB.

const FAB_PAGES = {
  // pageId : { titleKey, action }
  students:  { titleKey: 'students.form.addTitle', action: () => openAddStudentModal() },
  daily:     { titleKey: 'daily.save', action: () => openDailyReportModal() },
  hw:        { titleKey: 'hw.addTitle', action: () => openHomeworkModal() },
  incidents: { titleKey: 'inc.logTitle', action: () => openIncidentModal() },
  parents:   { titleKey: 'comms.sendTitle', action: () => openParentCommModal() },
  grades:    { titleKey: 'grades.newTitle', action: () => openNewAssessmentModal() },
  billing:   { titleKey: 'bill.newTitle', action: () => openNewInvoiceModal() },
  admissions:{ titleKey: 'adm.add', action: () => openNewAdmissionModal() },
  library:   { titleKey: 'lib.add', action: () => openNewBookModal() },
  transport: { titleKey: 'tr.add', action: () => openNewRouteModal() },
  timetable: { titleKey: 'tt.addTitle', action: () => openAddTimetable() },
};

const FAB_PERMISSION = {
  students: ['students.edit'],
  daily: ['daily_report.edit', 'daily_report.delete'],
  hw: ['homework.create', 'homework.edit'],
  grades: ['assessment.create', 'assessment.edit'],
  billing: ['billing.write', 'billing.class.write'],
  admissions: ['admissions.manage'],
  library: ['library.manage'],
  transport: ['transport.manage'],
  timetable: ['timetable.edit'],
  incidents: null,
  parents: null,
};

function _updateFabForPage(pageId) {
  const fab = document.getElementById('fab');
  if (!fab) return;
  const conf = FAB_PAGES[pageId];
  const perms = Array.isArray(window.APP?.permissions) ? window.APP.permissions : [];
  const required = Object.prototype.hasOwnProperty.call(FAB_PERMISSION, pageId) ? FAB_PERMISSION[pageId] : null;
  const allowed = window.APP?.is_admin === true ||
    (Array.isArray(required) && required.some((p) => perms.includes(p)));
  if (conf && allowed) {
    fab.style.display = 'flex';
    fab.setAttribute('aria-label', t(conf.titleKey));
    fab.setAttribute('title', t(conf.titleKey));
    fab._action = conf.action;
  } else {
    fab.style.display = 'none';
    fab._action = null;
  }
}
window._updateFabForPage = _updateFabForPage;

function _initFab() {
  const fab = document.getElementById('fab');
  if (!fab) return;

  fab.addEventListener('click', () => {
    if (typeof fab._action === 'function') {
      try { fab._action(); } catch (e) { console.error('[FAB]', e); }
    }
    if (window.APP.tg?.HapticFeedback) {
      window.APP.tg.HapticFeedback.impactOccurred('light');
    }
  });

  // Initial state
  _updateFabForPage(window.APP.currentPage || 'students');
}

// ─── DEMO BOOTSTRAP (browser preview without Telegram) ──────────────────────

function _demoBootstrap() {
  const today = new Date().toISOString().slice(0, 10);
  return {
    ok: true,
    schoolConfig: {
      school_id:    'SCH-DEMO',
      school_name:  'Demo International School',
      school_logo:  '',
      country:      'Myanmar',
      timezone:     'Asia/Yangon',
    },
    config: {
      subjects:         ['Mathematics', 'English', 'Science', 'Social Studies', 'Art', 'Music', 'PE'],
      attendance_codes: [
        { code: 'P', label: 'Present',  color: '#10B981' },
        { code: 'A', label: 'Absent',   color: '#EF4444' },
        { code: 'L', label: 'Leave',    color: '#3B82F6' },
        { code: 'T', label: 'Tardy',    color: '#F59E0B' },
        { code: 'S', label: 'Sick',     color: '#DC2626' },
        { code: 'E', label: 'Excused',  color: '#0891B2' },
        { code: 'H', label: 'Half-day', color: '#7C3AED' },
      ],
      incident_types:   ['Good Behaviour', 'Participation', 'Achievement', 'Concern', 'Health', 'Other'],
      severities:       ['Info', 'Low', 'Medium', 'High'],
      grades:           ['KG', 'P1', 'P2', 'P3', 'P4', 'P5', 'P6'],
    },
    currentTerm: { term_name: 'Term 1 2024-25', start_date: '2024-09-01', end_date: '2024-12-20', is_current: true },
    user: {
      teacher_id:   'T-DEMO',
      teacher_name: 'Demo Teacher',
      role:         'Teacher',
      classes:      'P3,P4',
      status:       'active',
    },
    students: [
      { student_id: 'STU-DEMO-0001', name_en: 'Alice Chen',   name_local: 'အေးချမ်း', class: 'P3', gender: 'F', grade: 'P3', status: 'Active', parent_tg_id: '', parent_name: 'Mrs. Chen', parent_phone: '+95 9 123 456 789', parent_email: 'chen@example.com', date_of_birth: '2017-03-14', home_color: 'blue' },
      { student_id: 'STU-DEMO-0002', name_en: 'Bob Tan',      name_local: 'ဘို',       class: 'P3', gender: 'M', grade: 'P3', status: 'Active', parent_tg_id: '123456', parent_name: 'Mr. Tan', parent_phone: '+95 9 222 333 444', date_of_birth: '2017-07-22', home_color: 'red' },
      { student_id: 'STU-DEMO-0003', name_en: 'Clara Myint',  name_local: 'ကလာ',     class: 'P4', gender: 'F', grade: 'P4', status: 'Active', parent_tg_id: '', parent_name: 'Daw Myint', parent_phone: '+95 9 555 666 777', date_of_birth: '2016-11-08', home_color: 'green' },
      { student_id: 'STU-DEMO-0004', name_en: 'David Lwin',   name_local: 'ဒေးဗစ်', class: 'P4', gender: 'M', grade: 'P4', status: 'Active', parent_tg_id: '', parent_name: 'U Lwin', parent_phone: '+95 9 888 999 000', date_of_birth: '2016-05-30', home_color: 'amber' },
    ],
    attendance: [
      { student_id: 'STU-DEMO-0001', class: 'P3', date: today, status: 'P' },
      { student_id: 'STU-DEMO-0002', class: 'P3', date: today, status: 'L' },
    ],
    dailyReports:   [],
    homework:       [],
    parentComms:    [],
    incidents:      [],
    timetable:      [],
    subjects:       [],
    terms:          [],
    monthlySummary: [],
    chatMessages:   [],
  };
}

// ─── GLOBAL TOAST ────────────────────────────────────────────────────────────

window.showToast = function(msg, duration = 2500) {
  const t = document.getElementById('toast');
  if (!t) return;
  t.textContent = msg;
  t.classList.add('show');
  clearTimeout(window._toastTimer);
  window._toastTimer = setTimeout(() => t.classList.remove('show'), duration);
};

// ─── GLOBAL MODAL HELPERS ────────────────────────────────────────────────────

window._modalStack = []; // stacked modal layers

window.openModal = function(html, onClose) {
  const overlay = document.getElementById('modalOverlay');
  overlay.classList.add('active');

  const layer = document.createElement('div');
  layer.className = 'modal-layer';
  // Every modal sheet gets a small "✕" in its top-right corner, in
  // addition to any Cancel button the form itself has — on a full-screen
  // mobile sheet there's no visible backdrop to tap to dismiss, so this is
  // often the only easy way to back out without finishing the form.
  // Inject the shared close control into any modal sheet, including sheets
  // with additional classes (e.g. "modal-sheet incident-form-sheet").
  // Skip injection when a caller already supplied its own close control.
  const closeButton = `<button type="button" class="modal-close-x" onclick="event.stopPropagation();closeModal()" aria-label="${t('common.close')}">✕</button>`;
  layer.innerHTML = html.replace(
    /(<div\s+[^>]*class=["'][^"']*\bmodal-sheet\b[^"']*["'][^>]*>)/i,
    (match) => match.includes('modal-close-x') ? match : match + closeButton
  );
  layer.onclick = function(e) {
    if (e.target === layer) closeModal();
  };
  overlay.appendChild(layer);

  window._modalStack.push({ layer, onClose });
};

window._modalEscapeHandler = window._modalEscapeHandler || function(e) {
  if (e.key !== 'Escape') return;
  if (document.getElementById('_passwordPromptModal')) return window._closePasswordPrompt();
  if (document.getElementById('_genericConfirmModal')) return window._closeGenericConfirm();
  if (window._modalStack?.length) window.closeModal();
};
if (!window._modalEscapeInstalled) {
  document.addEventListener('keydown', window._modalEscapeHandler);
  window._modalEscapeInstalled = true;
}

window.closeModal = function(onCloseOverride) {
  const overlay = document.getElementById('modalOverlay');
  const top = window._modalStack.pop();
  if (!top) {
    overlay.classList.remove('active');
    overlay.innerHTML = '';
    return;
  }
  if (top.closing) return;
  top.closing = true;
  top.layer.classList.add('is-closing');
  const removeLayer = () => {
    top.layer.remove();
    if (!window._modalStack.length) overlay.classList.remove('active');
    const cb = onCloseOverride || top.onClose;
    if (typeof cb === 'function') cb();
  };
  if (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) removeLayer();
  else setTimeout(removeLayer, 170);
};
// ─── GENERIC CONFIRM DIALOG (replaces native confirm()) ─────────────────────
window.showConfirm = function (title, message, confirmLabel, onConfirm, opts = {}) {
  const danger = opts.danger !== false;
  const wrap = document.createElement('div');
  wrap.id = '_genericConfirmModal';
  wrap.className = 'modal-overlay generic-confirm-overlay';
  wrap.setAttribute('role', 'dialog');
  wrap.setAttribute('aria-modal', 'true');
  wrap.innerHTML = `
    <div class="modal-sheet generic-confirm-sheet" onclick="event.stopPropagation()" style="max-width:380px">
      <div class="modal-handle"></div>
      <h3 class="modal-title">${esc(title)}</h3>
      <p class="modal-subtitle">${esc(message)}</p>
      <div class="generic-confirm-actions">
        <button class="${danger ? 'btn-danger solid' : 'btn-primary'}" id="_genericConfirmBtn">${esc(confirmLabel)}</button>
        <button class="btn-secondary" id="_genericConfirmCancel">${t('common.cancel')}</button>
      </div>
    </div>`;
  wrap.onclick = (e) => {
    if (e.target === wrap) window._closeGenericConfirm();
  };
  document.body.appendChild(wrap);
  requestAnimationFrame(() => wrap.classList.add('active'));

  document.getElementById('_genericConfirmCancel').onclick = window._closeGenericConfirm;
  document.getElementById('_genericConfirmBtn').onclick = () => {
    window._closeGenericConfirm();
    onConfirm();
  };
};

window._closeGenericConfirm = function () {
  const wrap = document.getElementById('_genericConfirmModal');
  if (!wrap) return;
  wrap.classList.remove('active');
  setTimeout(() => wrap.remove(), 160);
};

// Password entry dialog — keeps credential prompts inside the SCMS UI.
window.showPasswordPrompt = function (title, message, onSubmit) {
  const wrap = document.createElement('div');
  wrap.id = '_passwordPromptModal';
  wrap.className = 'modal-overlay generic-confirm-overlay';
  wrap.setAttribute('role', 'dialog');
  wrap.setAttribute('aria-modal', 'true');
  wrap.innerHTML = `
    <div class="modal-sheet generic-confirm-sheet password-prompt-sheet" onclick="event.stopPropagation()">
      <div class="modal-handle"></div>
      <h3 class="modal-title">${esc(title)}</h3>
      <p class="modal-subtitle password-prompt-message">${esc(message)}</p>
      <label class="field-label" for="_passwordPromptInput">${t('password.newLabel')}</label>
      <div class="password-prompt-input-wrap">
        <input class="form-input" id="_passwordPromptInput" type="password"
               autocomplete="new-password" minlength="6"
               placeholder="${esc(t('password.newPlaceholder'))}">
        <button type="button" class="password-prompt-toggle" id="_passwordPromptToggle"
                aria-label="${esc(t('password.show'))}">👁️</button>
      </div>
      <div class="generic-confirm-actions">
        <button class="btn-danger solid" id="_passwordPromptSubmit">${t('password.reset')}</button>
        <button class="btn-secondary" id="_passwordPromptCancel">${t('common.cancel')}</button>
      </div>
    </div>`;
  wrap.onclick = (e) => {
    if (e.target === wrap) window._closePasswordPrompt();
  };
  document.body.appendChild(wrap);

  const input = document.getElementById('_passwordPromptInput');
  const submit = document.getElementById('_passwordPromptSubmit');
  const cancel = document.getElementById('_passwordPromptCancel');
  const toggle = document.getElementById('_passwordPromptToggle');

  const submitValue = () => {
    const value = input?.value?.trim() || '';
    if (!value) {
      input?.focus();
      return;
    }
    window._closePasswordPrompt();
    onSubmit(value);
  };

  cancel.onclick = window._closePasswordPrompt;
  submit.onclick = submitValue;
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      e.preventDefault();
      submitValue();
    } else if (e.key === 'Escape') {
      window._closePasswordPrompt();
    }
  });
  toggle.onclick = () => {
    const isPassword = input.type === 'password';
    input.type = isPassword ? 'text' : 'password';
    toggle.textContent = isPassword ? '🙈' : '👁️';
    toggle.setAttribute('aria-label', isPassword ? t('password.hide') : t('password.show'));
  };

  requestAnimationFrame(() => {
    wrap.classList.add('active');
    input?.focus();
  });
};

window._closePasswordPrompt = function () {
  const wrap = document.getElementById('_passwordPromptModal');
  if (!wrap) return;
  wrap.classList.remove('active');
  setTimeout(() => wrap.remove(), 160);
};

// ─── SKELETON LOADING HELPER ─────────────────────────────────────────────────

window.skeletonCards = function(count = 3) {
  return Array.from({ length: count }, () => `
    <div class="skeleton-card">
      <div class="skeleton-line w60"></div>
      <div class="skeleton-line w40"></div>
      <div class="skeleton-line w80"></div>
    </div>
  `).join('');
};

// ─── EMPTY STATE HELPER ──────────────────────────────────────────────────────

window.emptyState = function(icon, title, subtitle = '') {
  return `
    <div class="empty-state">
      <div class="empty-icon">${icon}</div>
      <div class="empty-title">${esc(title)}</div>
      ${subtitle ? `<div class="empty-sub">${esc(subtitle)}</div>` : ''}
    </div>
  `;
};

// Run only after lexical constants (including FAB_PAGES) have initialized.
initApp();
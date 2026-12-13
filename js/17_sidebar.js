/**
 * SCMS v11 — 17_sidebar.js
 * Telegram-style slide-in sidebar — visible only on NATIVE app (Capacitor / PWA).
 *
 * Why?
 *   • Inside the Telegram WebApp, users already have Telegram's UI (back button,
 *     close button, menu) around the app. Adding our own sidebar duplicates
 *     navigation and feels heavy. So in TWA we hide it entirely.
 *   • In the native app there's no Telegram chrome — the user expects a
 *     hamburger / profile / chat / settings drawer like every other modern app.
 *     This sidebar fills that role.
 *
 * The sidebar lives in markup but is only displayed when isTWA() === false.
 */

'use strict';

const SIDEBAR_ITEMS = [
   { id: 'dashboard',  icon: '💻', key: 'sb.dashboard',   hideInTWA: false },
  { id: 'students',  icon: '👥', key: 'sb.students',   hideInTWA: false },
  { id: 'attend',    icon: '✓',  key: 'sb.attend', hideInTWA: false },
  { id: 'daily',     icon: '📋', key: 'sb.daily', hideInTWA: false },
  { id: 'hw',        icon: '📚', key: 'sb.hw',   hideInTWA: false },
  { id: 'grades',    icon: '🎓', key: 'module.grades',     hideInTWA: false },
  { id: 'billing',   icon: '💵', key: 'module.billing',    hideInTWA: false },
  { id: 'admissions', icon: '📝', key: 'module.admissions', hideInTWA: false },
  { id: 'library',    icon: '📚', key: 'module.library',    hideInTWA: false },
  { id: 'transport',  icon: '🚌', key: 'module.transport',  hideInTWA: false },
  { id: 'parents',   icon: '💬', key: 'module.parents', hideInTWA: false },
  { id: 'incidents', icon: '⚡', key: 'module.incidents',  hideInTWA: false },
  { id: 'leave',     icon: '🌴', key: 'sb.leave',       hideInTWA: false },
  { id: 'timetable', icon: '📅', key: 'module.timetable',  hideInTWA: false },
  { id: 'summary',   icon: '📊', key: 'module.summary', hideInTWA: false },
  { id: 'insights',  icon: '✨', key: 'module.summary', label: () => ({en:'Class Insights',my:'အတန်းအလိုက် အနှစ်ချုပ်',th:'ภาพรวมชั้นเรียน',jp:'クラス・インサイト',ms:'Class Insights',km:'ព័ត៌មានថ្នាក់រៀន',zh:'班级洞察'}[window.I18N?.current] || 'Class Insights'), hideInTWA: false },
  { id: 'website', icon: '🌐', key: 'sb.website', label: () => ({en:'School Website',my:'ကျောင်း Website',th:'เว็บไซต์โรงเรียน',jp:'学校ウェブサイト',ms:'Laman Web Sekolah',km:'គេហទំព័រសាលា',zh:'学校网站'}[window.I18N?.current] || 'School Website'), hideInTWA: false },
  // Items below are NATIVE-ONLY — hidden inside Telegram
  { id: 'chat',      icon: '🗨️', key: 'sb.chat', hideInTWA: true  },
];

const SIDEBAR_PERMISSION = Object.freeze({
  dashboard: 'dashboard.view',
  students: 'students.view',
  attend: 'attendance.view',
  daily: 'daily_report.edit',
  hw: 'homework.view',
  grades: 'assessment.view',
  billing: 'billing.view',
  admissions: 'admissions.view',
  library: 'library.view',
  transport: 'transport.view',
  leave: 'leave.view',
  insights: 'students.view',
});

function _sidebarCanAccess(pageId) {
  const A = window.APP || {};
  if (pageId === 'website') {
    if (typeof window.isSchoolWebsiteEnabled !== 'function' || !window.isSchoolWebsiteEnabled()) return false;
    // Keep sidebar visibility consistent with More; server-side RPC remains authoritative.
    if (A.is_admin) return true;
    const role = String(A.teacher_role || A.role || '').trim().toLowerCase().replace(/[ -]+/g, '_');
    const ownerOrAdmin = ['owner', 'school_owner', 'admin', 'super_admin'].includes(role);
    return ownerOrAdmin || (Array.isArray(A.permissions) && A.permissions.includes('website.manage'));
  }
  if (A.platform !== 'web' || A.is_admin) return true;
  const permission = SIDEBAR_PERMISSION[pageId];
  if (!permission) return true; // No permission contract exists for this module yet.
  if (pageId === 'billing') return Array.isArray(A.permissions) && (A.permissions.includes('billing.view') || A.permissions.includes('billing.class.view'));
  if (pageId === 'daily') return Array.isArray(A.permissions) && (A.permissions.includes('daily_report.edit') || A.permissions.includes('daily_report.delete'));
  return Array.isArray(A.permissions) && A.permissions.includes(permission);
}

function renderSidebar() {
  const sidebar = document.getElementById('sidebar');
  if (!sidebar) return;

  // Inside Telegram → don't render anything; the burger button is also hidden via CSS
  if (isTWA()) {
    sidebar.innerHTML = '';
    return;
  }

  // Optional modules are shown only if ticked in More → School Modules
  const enabledMods = (typeof getSidebarModuleIds === 'function') ? getSidebarModuleIds() : null;
  const isModule = id => (typeof MODULE_ITEMS !== 'undefined') && MODULE_ITEMS.some(m => m.id === id);
  const items = SIDEBAR_ITEMS
    .filter(it => !it.hideInTWA || !isTWA())
    .filter(it => !enabledMods || !isModule(it.id) || enabledMods.includes(it.id))
    .filter(it => _sidebarCanAccess(it.id));

  const A = window.APP;
  const cfg = A.config || {};
  const schoolLogo  = A.school_logo  || cfg.school_logo  || '';
  const schoolCover = A.school_cover || cfg.school_cover || '';
  const schoolName  = A.school_name || 'SCMS';
  const isAdmin = !!A.is_admin && A.platform === 'web';

  const schoolBadge = schoolLogo
    ? `<img src="${esc(schoolLogo)}" alt="" class="sidebar-school-logo"
         onerror="this.replaceWith(Object.assign(document.createElement('span'),{className:'sidebar-school-mark',textContent:'${esc(schoolName[0] || 'S')}'}))">`
    : `<span class="sidebar-school-mark">${esc(schoolName[0] || 'S')}</span>`;

  const coverStyle = schoolCover ? `style="background-image:url('${esc(schoolCover)}')"` : '';

  sidebar.innerHTML = `
    <div class="sidebar-header">
      <div class="sidebar-cover ${schoolCover ? 'has-cover' : ''}" ${coverStyle}>
        ${isAdmin ? `<button class="sidebar-cover-edit" onclick="openSchoolCoverModal()" aria-label="${esc(t('sb.changeCover'))}">${t('sb.cover')}</button>` : ''}
        <div class="sidebar-school-row sidebar-school-row-top">
          <div class="sidebar-logo-wrap">
            ${schoolBadge}
            ${isAdmin ? `<button class="sidebar-logo-edit" onclick="openSchoolLogoModal()" aria-label="${esc(t('sb.changeLogo'))}">📷</button>` : ''}
          </div>
          <span class="sidebar-school-name">${esc(schoolName)}</span>
        </div>
      </div>
    </div>

    <nav class="sidebar-nav">
      ${items.map(it => {
        const badgeCount = it.id === 'leave' ? (window.APP.pendingLeaveCount || 0) : 0;
        return `
        <button type="button" class="sidebar-item ${it.id === 'website' ? 'sidebar-item-website' : ''} ${window.APP.currentPage === it.id ? 'active' : ''}"
          data-page="${esc(it.id)}" aria-current="${window.APP.currentPage === it.id ? 'page' : 'false'}"
          ${it.id === 'website' ? `aria-label="${esc(it.label())}"` : ''}
          onclick="${it.id === 'website' ? 'openSchoolWebsite(this)' : `sidebarGo('${esc(it.id)}')`}">
          <span class="sidebar-icon" aria-hidden="true">${it.icon}</span>
          <span class="sidebar-label">${esc(typeof it.label === 'function' ? it.label() : t(it.key))}</span>
          ${badgeCount ? `<span class="sidebar-badge" aria-label="${badgeCount}">${badgeCount > 99 ? '99+' : badgeCount}</span>` : ''}
          ${it.id === 'website' ? '<span class="sidebar-item-chevron" aria-hidden="true">›</span>' : ''}
        </button>`;
      }).join('')}
    </nav>

    <div class="sidebar-footer">
      <button type="button" class="sidebar-item" onclick="sidebarGo('more')">
        <span class="sidebar-icon">⚙️</span>
        <span class="sidebar-label">${t('sb.settings')}</span>
      </button>
      <button type="button" class="sidebar-item sidebar-signout" onclick="closeSidebar(); confirmSignOut()">
        <span class="sidebar-icon">🚪</span>
        <span class="sidebar-label">${t('sb.signout')}</span>
      </button>
      <div class="sidebar-version">v${esc(SCMS_CONFIG.VERSION)} · ${esc(window.APP.platform)}</div>
    </div>`;
}

// School Website is its own page (Website Studio), not an in-app tab:
// close the drawer first, guard against double-taps, then navigate.
// The Studio header carries an always-visible "← SCMS" link back here.
window.openSchoolWebsite = function(btn) {
  if (btn && btn.dataset.navigating === '1') return;
  if (btn) { btn.dataset.navigating = '1'; btn.setAttribute('aria-busy', 'true'); btn.classList.add('is-navigating'); }
  closeSidebar();
  window.location.href = 'school-website/create.html';
};

window.sidebarGo = function(pageId) {
  closeSidebar();
  setTimeout(() => goToPage(pageId), 200);
};

window.openSidebar = function() {
  if (isTWA()) return;   // never opens inside Telegram
  document.getElementById('sidebar').classList.add('open');
  document.getElementById('sidebarBackdrop').classList.add('open');
  window.APP.sidebarOpen = true;
};

window.closeSidebar = function() {
  document.getElementById('sidebar').classList.remove('open');
  document.getElementById('sidebarBackdrop').classList.remove('open');
  window.APP.sidebarOpen = false;
};

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && window.APP && window.APP.sidebarOpen) closeSidebar();
});

window.toggleSidebar = function() {
  if (window.APP.sidebarOpen) closeSidebar(); else openSidebar();
};

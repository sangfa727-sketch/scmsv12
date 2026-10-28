/**
 * SCMS v12 — Smart Staff Chat
 * UX layer: one compact communication center with a hard separation between
 * School Chat and AI Operations. The official-announcement composer uses
 * server-verified recipient previews and sends through the authorized RPC.
 */
'use strict';

let _chatChannel = 'staff';
let _chatPollTimer = null;
let _directPollBusy = false;
let _chatScrollLock = false;
let _chatMode = (() => {
  try { return localStorage.getItem('scms_chat_mode') === 'ai' ? 'ai' : 'school'; }
  catch (_) { return 'school'; }
})();
let _chatTypeMenuOpen = false;
let _chatVisibleTypes = (() => {
  const defaults = {staff:true,announcements:true,direct:true,departments:true,tickets:true,events:true};
  try { const saved = JSON.parse(localStorage.getItem('scms_chat_visible_types') || 'null'); if (saved && typeof saved === 'object') Object.keys(defaults).forEach(id => { if (typeof saved[id] === 'boolean') defaults[id] = saved[id]; }); } catch (_) {}
  return defaults;
})();
let _adminGradeRecipients = [];
let _adminAllStaffRecipients = [];
let _adminTeacherRecipients = [];
let _adminRecipientRequestId = 0;
let _adminRecipientLoading = false;
let _directConversationId = null;
let _announcementId = null;
let _announcementOpenRequest = 0;
let _chatUnreadRefreshRequest = 0;
let _directPeer = null;
let _directStaff = [];
let _directConversations = [];

// Re-render the dynamic Chat workspace when the global language changes.
// The i18n engine already emits languageChanged; Chat owns its own innerHTML,
// so a DOM-only translation pass cannot update these runtime templates.
if (!window.__SCMS_CHAT_I18N_BOUND__) {
  window.__SCMS_CHAT_I18N_BOUND__ = true;
  window.addEventListener('languageChanged', () => {
    if (window.APP?.currentPage !== 'chat') return;
    const active = document.activeElement;
    const draft = active && /^(INPUT|TEXTAREA)$/.test(active.tagName) ? active.value : '';
    const draftId = active?.id || '';
    renderChat();
    if (draftId && draft) {
      const next = document.getElementById(draftId);
      if (next) { next.value = draft; next.dispatchEvent(new Event('input', {bubbles:true})); }
    }
  });
}

function _chatIcon(name) {
  const icons = {
    chat:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>',
    send:'<svg viewBox="0 0 24 24" aria-hidden="true"><line x1="22" y1="2" x2="11" y2="13"/><polygon points="22 2 15 22 11 13 2 9 22 2"/></svg>',
    bot:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="3"/><path d="M8 10h.01M16 10h.01M8 15c1.5 1 6.5 1 8 0M12 5V2M9 2h6"/></svg>',
    calendar:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="4" width="18" height="17" rx="2"/><path d="M16 2v4M8 2v4M3 10h18M8 14h3M8 17h5"/></svg>',
    clock:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>',
    checklist:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m4 6 2 2 4-4M12 7h8M4 14l2 2 4-4M12 15h8M4 21h16"/></svg>',
    sunrise:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2v3M4.93 4.93l2.12 2.12M2 12h3M19 12h3M16.95 7.05l2.12-2.12M4 19h16M6 16a6 6 0 0 1 12 0M12 10v3"/></svg>',
    users:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/></svg>'
  };
  return icons[name] || icons.chat;
}

function _verifiedStaffList() {
  const app = window.APP || {};
  const candidates = app.teacherDirectory || app.teachers || app.staff || [];
  if (!Array.isArray(candidates)) return [];
  const schoolId = app.school_id;
  return candidates.filter(t =>
    t && t.teacher_id && t.teacher_name &&
    (!schoolId || !t.school_id || t.school_id === schoolId) &&
    String(t.status || 'active').toLowerCase() === 'active'
  );
}

function _gradeRecipientPreview() {
  // Recipient preview must come only from the server-authorized result.
  return Array.isArray(_adminGradeRecipients) ? _adminGradeRecipients : [];
}

function _adminRecipientRows(type,target) {
  // Each target mode uses only its own server-verified preview; never borrow Grade state.
  if (type === 'teacher') return _adminTeacherRecipients;
  if (type === 'all_staff') return _adminAllStaffRecipients;
  return _adminGradeRecipients;
}

function _renderAdminComposer() {
  if (!window.APP?.is_admin) return '';
  const recipients = _adminGradeRecipients;
  return `
    <section class="smart-chat-admin-card" role="dialog" aria-modal="true" aria-label="${t('chat.adminComposer')}">
      <div class="smart-chat-section-head">
        <div>
          <div class="smart-chat-kicker">${t('chat.adminTools')}</div>
          <h2>${t('chat.officialMessage')}</h2>
          <p>${t('chat.officialMessageHint')}</p>
        </div>
        <span class="smart-chat-preview-badge">${t('chat.serverVerified')}</span>
        <button type="button" class="smart-chat-composer-close" onclick="_toggleAnnouncementComposer(false)" aria-label="${t('chat.closeOfficialMessage')}" title="${t('chat.closeOfficialMessage')}">×</button>
      </div>

      <div class="smart-chat-form-grid">
        <label>${t('chat.recipientType')}
          <select id="adminMsgRecipientType" onchange="_loadAdminRecipientPreview()">
            <option value="all_staff">${t('chat.allStaff')}</option>
            <option value="grade" selected>${t('chat.grade')}</option>
            <option value="teacher">${t('chat.individualTeacher')}</option>
          </select>
        </label>
        <label id="adminMsgGradeWrap">${t('chat.grade')}
          <select id="adminMsgGrade" onchange="_loadAdminRecipientPreview('grade',this.value)">
            <option value="" selected>${t('chat.loadingGrades')}</option>
          </select>
        </label>
        <label id="adminMsgTeacherWrap" style="display:none">${t('chat.teacher')}
          <select id="adminMsgTeacher" onchange="_refreshAdminComposerPreview()">
            <option value="">${t('chat.selectTeacher')}</option>
          </select>
        </label>
        <label>${t('chat.messageType')}
          <select id="adminMsgType" onchange="_refreshAdminComposerPreview()">
            <option value="announcement" selected>${t('chat.announcement')}</option>
            <option value="task">${t('chat.officialTask')}</option>
            <option value="notice">${t('chat.staffNotice')}</option>
          </select>
        </label>
        <label>${t('chat.reason')}
          <input id="adminMsgReason" value="${t('chat.officialCommunication')}"
                 oninput="_refreshAdminComposerPreview()">
        </label>
      </div>

      <label class="smart-chat-body-field">${t("chat.messageBody")}
        <textarea id="adminMsgBody" rows="3" placeholder="${t('chat.writeOfficialMessage')}" oninput="_refreshAdminComposerPreview()"></textarea>
      </label>

      <div class="smart-chat-routing-status blocked" id="adminMsgRoutingStatus">
        <span class="smart-chat-status-dot"></span>
        <div><strong id="adminMsgRoutingTitle">${t('chat.checkingRecipients')}</strong><small id="adminMsgRoutingNames"></small></div>
      </div>

      <div class="smart-chat-official-preview" id="adminMsgPreview"></div>

      <div class="smart-chat-form-actions">
        <button type="button" class="btn-secondary" onclick="_loadAdminRecipientPreview()">${t('chat.refreshRecipients')}</button>
        <button type="button" class="smart-chat-send-disabled" id="adminMsgSendBtn" onclick="sendOfficialAnnouncement()" disabled>
          ${t('chat.sendOfficialMessage')}
        </button>
      </div>
      <p id="adminMsgSendHint" class="smart-chat-send-hint" role="status" aria-live="polite">${t('chat.checkingRecipients')}</p>
    </section>`;
}

async function _loadAdminRecipientPreview(type = null, target = null) {
  let requestId = 0;
  try {
    if (!window.API?.getChatRecipientPreview || !window.APP?.is_admin) return;
    const selectedType = type || document.getElementById('adminMsgRecipientType')?.value || 'grade';
    requestId = ++_adminRecipientRequestId;
    _adminRecipientLoading = true;
    if (selectedType === 'teacher') _adminTeacherRecipients = [];
    else if (selectedType === 'all_staff') _adminAllStaffRecipients = [];
    else _adminGradeRecipients = [];
    _refreshAdminComposerPreview();
    if (selectedType === 'grade' && window.API?.getChatGradeTargets) {
      try {
        const grades = await API.getChatGradeTargets();
        if (requestId !== _adminRecipientRequestId) return;
        const select = document.getElementById('adminMsgGrade');
        if (select) {
          const current = target || select.value || grades[0] || '';
          select.innerHTML = grades.length
            ? grades.map(g => `<option value="${esc(g)}">${esc(g)}</option>`).join('')
            : `<option value="" selected>${t('chat.noGradesAvailable')}</option>`;
          select.value = grades.includes(current) ? current : (grades[0] || '');
        }
      } catch (_) {
        const select = document.getElementById('adminMsgGrade');
        if (select) select.innerHTML = `<option value="" selected>${t('chat.noGradesAvailable')}</option>`;
      }
    }
    const grade = target || document.getElementById('adminMsgGrade')?.value || null;
    const rows = await API.getChatRecipientPreview(selectedType, selectedType === 'all_staff' ? null : (selectedType === 'teacher' ? (document.getElementById('adminMsgTeacher')?.value || null) : grade));
    if (requestId !== _adminRecipientRequestId) return;
    if (selectedType === 'teacher') {
      _adminTeacherRecipients = Array.isArray(rows) ? rows : [];
      const select = document.getElementById('adminMsgTeacher');
      if (select) {
        const current = select.value;
        select.innerHTML = `<option value="">${t('chat.selectTeacher')}</option>` +
          _adminTeacherRecipients.map(staffRow => `<option value="${esc(staffRow.teacher_id)}">${esc(staffRow.teacher_name)} · ${esc(staffRow.role || t('chat.teacher'))}</option>`).join('');
        if (_adminTeacherRecipients.some(t => t.teacher_id === current)) select.value = current;
      }
    } else if (selectedType === 'grade') {
      _adminGradeRecipients = Array.isArray(rows) ? rows : [];
    } else if (selectedType === 'all_staff') {
      _adminAllStaffRecipients = Array.isArray(rows) ? rows : [];
    }
    _refreshAdminComposerPreview();
  } catch (e) {
    if (requestId && requestId !== _adminRecipientRequestId) return;
    const failedType = type || document.getElementById('adminMsgRecipientType')?.value || 'grade';
    if (failedType === 'teacher') _adminTeacherRecipients = [];
    else if (failedType === 'all_staff') _adminAllStaffRecipients = [];
    else _adminGradeRecipients = [];
    _refreshAdminComposerPreview();
  } finally {
    if (requestId && requestId === _adminRecipientRequestId) {
      _adminRecipientLoading = false;
      _refreshAdminComposerPreview();
    }
  }
}

function _showChatSuccessFeedback(message) {
  if (!message) return;
  const previous = document.querySelector('.smart-chat-feedback');
  if (previous) previous.remove();
  const feedback = document.createElement('div');
  feedback.className = 'smart-chat-feedback smart-chat-feedback-success';
  feedback.setAttribute('role', 'status');
  feedback.setAttribute('aria-live', 'polite');
  feedback.textContent = String(message);
  (document.getElementById('page-chat') || document.body).appendChild(feedback);
  requestAnimationFrame(() => feedback.classList.add('show'));
  window.setTimeout(() => {
    feedback.classList.remove('show');
    window.setTimeout(() => feedback.remove(), 220);
  }, 3200);
}

window.sendOfficialAnnouncement = async function() {
  if (!window.APP?.is_admin || !window.API?.createStaffAnnouncement) return false;
  const recipientType = document.getElementById('adminMsgRecipientType')?.value || 'grade';
  const grade = document.getElementById('adminMsgGrade')?.value || null;
  const teacherId = document.getElementById('adminMsgTeacher')?.value || null;
  const target = recipientType === 'all_staff' ? null : (recipientType === 'teacher' ? teacherId : grade);
  const messageType = document.getElementById('adminMsgType')?.value || 'announcement';
  const reason = document.getElementById('adminMsgReason')?.value.trim() || '';
  const body = document.getElementById('adminMsgBody')?.value.trim() || '';
  const btn = document.getElementById('adminMsgSendBtn');
  const recipients = _adminRecipientRows(recipientType, target);
  if (!recipients.length || (recipientType === 'teacher' && !teacherId)) {
    showToast(t('chat.noVerifiedRecipient'));
    return false;
  }
  if (!reason || !body) {
    showToast(t('chat.reasonBodyRequired'));
    return false;
  }
  if (btn) btn.disabled = true;
  try {
    const result = await API.createStaffAnnouncement(recipientType, target, messageType, reason, body);
    if (!result?.ok) throw new Error(result?.error || t('chat.sendFailed'));
    if (btn) btn.innerHTML = '✓ ' + t('chat.sent');
    _showChatSuccessFeedback(t('chat.officialMessageSent', {count: result.recipient_count}));
    document.getElementById('adminMsgBody').value = '';
    setTimeout(() => {
      if (btn) { btn.innerHTML = t('chat.sendOfficialMessage'); btn.disabled = false; }
      _refreshAdminComposerPreview();
    }, 900);
  } catch (e) {
    showToast(t('chat.officialMessageFailed'));
    if (btn) btn.disabled = false;
  }
  return false;
};

window._refreshAdminComposerPreview = function() {
  const box = document.getElementById('adminMsgPreview');
  if (!box) return;
  const recipientType = document.getElementById('adminMsgRecipientType')?.value || 'grade';
  const grade = document.getElementById('adminMsgGrade')?.value || '';
  const teacherId = document.getElementById('adminMsgTeacher')?.value || '';
  const type = document.getElementById('adminMsgType')?.value || 'announcement';
  const reason = document.getElementById('adminMsgReason')?.value.trim() || '—';
  const body = document.getElementById('adminMsgBody')?.value.trim() || '—';
  const recipients = _adminRecipientRows(recipientType, recipientType === 'teacher' ? teacherId : grade);
  const selectedTeacher = recipientType === 'teacher' ? _adminTeacherRecipients.find(t => t.teacher_id === teacherId) : null;
  const gradeWrap = document.getElementById('adminMsgGradeWrap');
  const teacherWrap = document.getElementById('adminMsgTeacherWrap');
  if (gradeWrap) gradeWrap.style.display = recipientType === 'grade' ? '' : 'none';
  if (teacherWrap) teacherWrap.style.display = recipientType === 'teacher' ? '' : 'none';
  const validRecipient = recipientType === 'teacher' ? !!selectedTeacher : recipients.length > 0;
  const status = document.getElementById('adminMsgRoutingStatus');
  const title = document.getElementById('adminMsgRoutingTitle');
  const names = document.getElementById('adminMsgRoutingNames');
  if (status) status.className = 'smart-chat-routing-status ' + (validRecipient && !_adminRecipientLoading ? 'verified' : 'blocked');
  if (title) title.textContent = _adminRecipientLoading ? t('chat.checkingRecipients') : validRecipient ? (recipientType === 'teacher' ? t('chat.oneVerifiedRecipient') : recipients.length + ' ' + t('chat.verifiedRecipients')) : t('chat.noVerifiedRecipient');
  if (names) names.textContent = _adminRecipientLoading ? t('chat.checkingRecipients') : validRecipient ? (recipientType === 'teacher' ? selectedTeacher.teacher_name : recipients.map(t => t.teacher_name).join(', ')) : (recipientType === 'grade' && grade ? t('chat.gradeRecipientsMissing') : t('chat.noVerifiedSameSchoolRecipient'));
  const sendBtn = document.getElementById('adminMsgSendBtn');
  const hasReason = !!reason && reason !== '—';
  const hasBody = !!body && body !== '—';
  const canSend = !_adminRecipientLoading && !!window.APP?.is_admin && hasReason && hasBody && validRecipient;
  if (sendBtn) {
    sendBtn.disabled = !canSend;
    sendBtn.classList.toggle('smart-chat-send-ready', canSend);
    sendBtn.classList.toggle('smart-chat-send-disabled', !canSend);
  }
  const sendHint = document.getElementById('adminMsgSendHint');
  if (sendHint) {
    const hint = _adminRecipientLoading
      ? t('chat.checkingRecipients')
      : !validRecipient
        ? (recipientType === 'teacher' && !teacherId ? t('chat.selectTeacher') : t('chat.noVerifiedSameSchoolRecipient'))
        : (!hasReason || !hasBody ? t('chat.reasonBodyRequired') : t('chat.verifiedRecipients'));
    sendHint.textContent = hint;
    sendHint.dataset.state = canSend ? 'ready' : 'blocked';
  }
  const header = type === 'announcement' ? t('chat.officialAnnouncements') : type === 'task' ? t('chat.officialStaffTask') : t('chat.staffNotice');
  const targetLabel = recipientType === 'all_staff' ? t('chat.allStaff') : recipientType === 'grade' ? t('chat.gradePrefix') + grade : t('chat.individualPrefix') + (selectedTeacher?.teacher_name || t('chat.selectTeacher'));
  box.innerHTML = `
    <div class="smart-chat-preview-label">${t('chat.systemGeneratedHeader')}</div>
    <div class="smart-chat-preview-header">${esc(header)}</div>
    <div class="smart-chat-preview-meta">${esc(targetLabel)} · ${t('chat.verifiedRecipients')}: ${validRecipient ? (recipientType === 'teacher' ? 1 : recipients.length) : 0}</div>
    <div class="smart-chat-preview-reason"><strong>${t('chat.reason')}</strong><span>${esc(reason)}</span></div>
    <div class="smart-chat-preview-body">${esc(body).replace(/\\n/g, '<br>')}</div>
  `;
};


(function _installSmartChatUxPatch(){
  if (document.getElementById('smart-chat-ux-patch')) return;
  const s=document.createElement('style');
  s.id='smart-chat-ux-patch';
  s.textContent=`
    /* Desktop keeps the existing SCMS shell; the full-screen workspace is mobile-only. */
    .sc-chat-topbar{display:none}
    @media(min-width:761px){
      #page-chat .smart-chat-nav-back{display:none!important}
      #page-chat .smart-chat-shell{width:100%;max-width:none;min-width:0}
      #page-chat .smart-chat-hero{display:flex;align-items:center;gap:22px;width:100%;min-width:0}
      #page-chat .smart-chat-hero>div:first-of-type{flex:1 1 auto;min-width:0}
      #page-chat .smart-chat-mode-switch{display:flex;flex:0 0 auto;align-items:center;gap:6px;margin:0 0 0 auto}
      #page-chat .smart-chat-mode-switch button{white-space:nowrap}
      #page-chat .smart-chat-identity{display:none!important}
      #page-chat #smartChatQuickNav{width:100%;min-width:0;overflow:visible}
      #page-chat .smart-chat-quick-nav-track{display:grid!important;grid-template-columns:repeat(6,minmax(0,1fr));gap:8px;width:100%;min-width:0;overflow:visible}
      #page-chat .smart-chat-quick-channel-wrap{display:flex;min-width:0;width:100%;flex:1 1 0;box-sizing:border-box}
      #page-chat .smart-chat-quick-channel{display:flex;justify-content:center;align-items:center;gap:7px;flex:1 1 auto;width:100%;min-width:0;padding-inline:8px;white-space:normal;overflow-wrap:anywhere}
      #page-chat .smart-chat-quick-channel-name{min-width:0;overflow-wrap:anywhere;text-align:center}
      #page-chat .smart-chat-quick-channel-hide{display:none!important}
      #page-chat .smart-chat-school-grid{display:grid!important;grid-template-columns:minmax(220px,260px) minmax(0,1fr);gap:18px;width:100%;min-width:0;max-width:none}
      #page-chat .smart-chat-school-grid>.smart-chat-channel-list{display:flex;min-width:0;width:100%}
      #page-chat .smart-chat-school-grid>.smart-chat-conversation{display:flex;min-width:0;width:100%;max-width:none;flex:1 1 auto}
      #page-chat #smartChatModeBody{width:100%;min-width:0}
    }
    @media(max-width:760px){
      html.scms-chat-workspace #page-chat .smart-chat-shell{height:100dvh;min-height:100dvh;display:flex;flex-direction:column;gap:0;padding:0;overflow:hidden}
      html.scms-chat-workspace #page-chat .sc-chat-topbar{position:relative;z-index:30;display:grid;grid-template-columns:44px minmax(0,1fr) 44px;align-items:center;gap:10px;flex:0 0 auto;padding:calc(8px + env(safe-area-inset-top)) 12px 10px;border-bottom:1px solid var(--border);background:color-mix(in srgb,var(--surface) 94%,var(--sc-chat-accent))}
      html.scms-chat-workspace #page-chat .sc-chat-top-action{width:38px;height:38px;display:grid;place-items:center;border:1px solid var(--border);border-radius:50%;background:var(--bg2);color:var(--text);transition:transform .18s ease,background .18s ease,box-shadow .18s ease}
      #page-chat .smart-chat-nav-back{order:0;display:grid;place-items:center;flex:0 0 36px;width:36px;min-width:36px;height:36px;padding:0;border-radius:11px;font-size:0;line-height:1}
      #page-chat .smart-chat-nav-back .smart-chat-nav-icon{display:block;font-size:25px;font-weight:500;line-height:1}
      #page-chat .smart-chat-nav-back .smart-chat-nav-label{display:none}
      html.scms-chat-workspace #page-chat .sc-chat-top-action:active{transform:scale(.92)}
      html.scms-chat-workspace #page-chat .sc-chat-mode-pill svg,html.scms-chat-workspace #page-chat .sc-chat-type-option svg{width:18px;height:18px;flex:0 0 18px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
      html.scms-chat-workspace #page-chat .sc-chat-mode-pill{justify-self:center;display:flex;align-items:center;gap:8px;max-width:100%;min-width:0;min-height:42px;padding:0 16px;border:1px solid var(--border);border-radius:999px;background:var(--surface);color:var(--text);font-weight:750;box-shadow:0 3px 12px rgba(20,30,55,.06);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;transition:background .2s ease,border-color .2s ease,transform .2s ease}
      html.scms-chat-workspace #page-chat .sc-chat-mode-pill:active{transform:scale(.97)}
      html.scms-chat-workspace #page-chat .smart-chat-quick-channel-wrap{display:flex;align-items:center;gap:3px;flex:0 0 auto;padding:2px;border:1px solid transparent;border-radius:15px}
      html.scms-chat-workspace #page-chat .smart-chat-quick-channel-wrap:has(.smart-chat-quick-channel.active){background:color-mix(in srgb,var(--sc-chat-accent) 8%,var(--surface))}
      html.scms-chat-workspace #page-chat .smart-chat-quick-channel{min-height:46px;padding:0 13px;border-radius:13px;box-shadow:0 1px 2px rgba(0,0,0,.04)}
      html.scms-chat-workspace #page-chat .smart-chat-quick-channel-hide{display:grid;place-items:center;width:23px;height:23px;flex:0 0 23px;border:1px solid var(--border);border-radius:50%;background:var(--surface);color:var(--muted);font-size:15px;line-height:1;opacity:.72}
      html.scms-chat-workspace #page-chat .smart-chat-quick-channel-hide:active{transform:scale(.9);opacity:1}
      html.scms-chat-workspace #page-chat .smart-chat-direct-people{display:flex;flex:1 1 auto;flex-direction:column;gap:7px;min-height:0;overflow-x:hidden;overflow-y:auto;padding:8px 10px max(14px,env(safe-area-inset-bottom));-webkit-overflow-scrolling:touch;touch-action:pan-y}
      html.scms-chat-workspace #page-chat .smart-chat-direct-person{display:flex;width:100%;align-items:center;gap:10px;margin:0;padding:10px;text-align:left;border:1px solid var(--border);border-radius:15px;background:var(--surface);color:var(--text);box-shadow:0 1px 3px rgba(0,0,0,.04);transition:background .16s ease,border-color .16s ease,transform .16s ease}
      html.scms-chat-workspace #page-chat .smart-chat-direct-person:active{transform:scale(.99)}
      html.scms-chat-workspace #page-chat .smart-chat-direct-person:hover,html.scms-chat-workspace #page-chat .smart-chat-direct-person.active{background:var(--bg2);border-color:var(--accent)}
      html.scms-chat-workspace #page-chat .smart-chat-direct-open{display:grid;place-items:center;width:28px;height:28px;flex:0 0 28px;border:1px solid var(--border);border-radius:50%;background:var(--bg2);color:var(--accent);font-size:17px;font-weight:800}
      html.scms-chat-workspace #page-chat .sc-chat-type-empty{padding:12px 10px;color:var(--muted);font-size:12px;text-align:center}
      html.scms-chat-workspace #page-chat .sc-chat-type-option .sc-chat-type-enable{display:grid;place-items:center;width:28px;height:28px;border:1px solid var(--border);border-radius:50%;color:var(--sc-chat-accent);font-size:18px;font-weight:800}
      html.scms-chat-workspace #page-chat .sc-chat-type-menu{position:absolute;top:calc(100% + 6px);right:8px;width:min(228px,calc(100vw - 20px));max-height:min(42dvh,320px);box-sizing:border-box;overflow-x:hidden;overflow-y:auto;overscroll-behavior:contain;-webkit-overflow-scrolling:touch;padding:5px;border:1px solid var(--border);border-radius:14px;background:var(--surface);box-shadow:0 12px 30px rgba(0,0,0,.2);transform-origin:top right;animation:scChatMenuIn .18s cubic-bezier(.2,.8,.2,1) both}
      html.scms-chat-workspace #page-chat .sc-chat-type-menu[hidden]{display:none}
      html.scms-chat-workspace #page-chat .sc-chat-type-option{display:flex;align-items:center;gap:8px;width:100%;min-height:42px;padding:7px 8px;border-radius:10px;text-align:left;color:var(--text);transition:background .16s ease,transform .16s ease}
      html.scms-chat-workspace #page-chat .sc-chat-type-row{display:flex;align-items:center;gap:5px}
      html.scms-chat-workspace #page-chat .sc-chat-type-row .sc-chat-type-option{flex:1;min-width:0;width:auto}
      html.scms-chat-workspace #page-chat .sc-chat-type-enable{display:grid;place-items:center;width:30px;height:30px;flex:0 0 30px;border:1px solid var(--border);border-radius:50%;background:var(--bg2);color:var(--sc-chat-accent);font-size:17px;font-weight:800}
      html.scms-chat-workspace #page-chat .sc-chat-type-enable:active{transform:scale(.92)}
      html.scms-chat-workspace #page-chat .sc-chat-type-option:active{transform:scale(.985)}
      html.scms-chat-workspace #page-chat .sc-chat-type-option.active{background:color-mix(in srgb,var(--sc-chat-accent) 12%,var(--surface))}
      html.scms-chat-workspace #page-chat .sc-chat-type-option .sc-chat-type-copy{display:flex;flex-direction:column;gap:2px;min-width:0;flex:1}
      html.scms-chat-workspace #page-chat .sc-chat-type-option small{font-size:10px;color:var(--muted)}
      html.scms-chat-workspace #page-chat .sc-chat-workspace-content{display:flex;flex:1 1 auto;flex-direction:column;min-height:0;overflow-y:auto;overflow-x:hidden;-webkit-overflow-scrolling:touch;touch-action:pan-y;padding:0 0 max(8px,env(safe-area-inset-bottom))}
      html.scms-chat-workspace #page-chat .smart-chat-hero{display:none!important}
      html.scms-chat-workspace #page-chat .smart-chat-mode-switch{display:none!important}
      html.scms-chat-workspace #page-chat .smart-chat-shell #smartChatQuickNav{flex:0 0 auto;padding-inline:12px}
      html.scms-chat-workspace #page-chat .smart-chat-shell #smartChatModeBody{min-height:0}
      html.scms-chat-workspace #appHeader,html.scms-chat-workspace #sidebar,html.scms-chat-workspace #sidebarBackdrop,html.scms-chat-workspace #tabBar,html.scms-chat-workspace #fab{display:none!important}
      html.scms-chat-workspace #pages{padding-top:0!important}
      html.scms-chat-workspace #page-chat{height:100dvh!important;min-height:100dvh!important;margin:0!important;padding:0!important}
      html.scms-chat-workspace #page-chat .smart-chat-shell{min-height:100dvh;box-sizing:border-box}
      html.scms-chat-workspace #page-chat .sc-chat-workspace-content{display:flex;flex:1 1 auto;flex-direction:column;min-height:0;overflow:hidden}
      html.scms-chat-workspace #page-chat #smartChatQuickNav{flex:0 0 auto}
      html.scms-chat-workspace #page-chat #smartChatModeBody{display:flex;flex:1 1 auto;flex-direction:column;min-height:0;overflow:hidden}
      html.scms-chat-workspace #page-chat #smartChatModeBody>.smart-chat-school-grid{display:flex;flex:1 1 auto;min-height:0;overflow:hidden}
      html.scms-chat-workspace #page-chat .smart-chat-school-grid>.smart-chat-channel-list{display:none!important}
      html.scms-chat-workspace #page-chat .smart-chat-school-grid{height:100%;width:100%;flex:1 1 auto;min-height:0}
      html.scms-chat-workspace #page-chat .smart-chat-conversation{display:flex;flex:1 1 auto;width:100%;height:100%;min-width:0;min-height:0;flex-direction:column;overflow:hidden;border-radius:0}
      html.scms-chat-workspace #page-chat .smart-chat-conversation .chat-stream{display:block;flex:1 1 0;max-height:none;min-height:0;height:100%;overflow-x:hidden;overflow-y:auto;overscroll-behavior:contain;-webkit-overflow-scrolling:touch;touch-action:pan-y;padding:12px 10px}
      html.scms-chat-workspace #page-chat .smart-chat-conversation .chat-composer{position:sticky;bottom:0;z-index:20;flex:0 0 auto;margin:8px 10px max(10px,env(safe-area-inset-bottom));padding:7px;gap:8px;border:1px solid var(--border);border-radius:24px;background:var(--surface);box-shadow:0 4px 18px rgba(0,0,0,.08)}
      html.scms-chat-workspace #page-chat .smart-chat-conversation .chat-composer textarea{min-width:0;min-height:40px;max-height:112px;border:1px solid transparent;border-radius:19px;background:var(--bg2);padding:10px 13px}
      html.scms-chat-workspace #page-chat .smart-chat-conversation .chat-composer textarea:focus{border-color:color-mix(in srgb,var(--accent) 45%,var(--border))}
      html.scms-chat-workspace #page-chat .smart-chat-conversation .chat-send-btn{width:42px;height:42px;flex:0 0 42px}
    }
    @keyframes scChatMenuIn{from{opacity:0;transform:translateY(-5px) scale(.97)}to{opacity:1;transform:translateY(0) scale(1)}}
    @media(prefers-reduced-motion:reduce){html.scms-chat-workspace #page-chat *,html.scms-chat-workspace #page-chat *::before,html.scms-chat-workspace #page-chat *::after{animation-duration:.01ms!important;transition-duration:.01ms!important}}
    #page-chat .smart-chat-quick-channel-wrap{display:flex;align-items:center;gap:3px;flex:0 0 auto;padding:2px;border:1px solid transparent;border-radius:15px}
    #page-chat .smart-chat-quick-channel-wrap:has(.smart-chat-quick-channel.active){background:color-mix(in srgb,var(--sc-chat-accent) 8%,var(--surface))}
    #page-chat .smart-chat-quick-channel-hide{display:grid;place-items:center;width:23px;height:23px;flex:0 0 23px;border:1px solid var(--border);border-radius:50%;background:var(--surface);color:var(--muted);font-size:15px;line-height:1;opacity:.72}
    #page-chat .smart-chat-quick-channel-hide:hover{opacity:1;color:var(--text);background:var(--bg2)}
    #page-chat .smart-chat-quick-channel-hide:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
    #page-chat .sc-chat-type-empty{padding:12px 10px;color:var(--muted);font-size:12px;text-align:center}
    #page-chat .sc-chat-type-option .sc-chat-type-enable{display:grid;place-items:center;width:28px;height:28px;flex:0 0 28px;border:1px solid var(--border);border-radius:50%;color:var(--accent);font-size:18px;font-weight:800}
    .smart-chat-direct-people{display:flex;flex:1 1 auto;flex-direction:column;gap:7px;min-height:0;overflow-x:hidden;overflow-y:auto;padding:8px 10px 14px;-webkit-overflow-scrolling:touch;touch-action:pan-y}
    .smart-chat-direct-person{display:flex;width:100%;align-items:center;gap:10px;margin:0;padding:10px;text-align:left;border:1px solid var(--border);border-radius:15px;background:var(--surface);color:var(--text);box-shadow:0 1px 3px rgba(0,0,0,.04);transition:background .16s ease,border-color .16s ease,transform .16s ease}
    .smart-chat-direct-person:active{transform:scale(.99)}
    .smart-chat-direct-person:hover,.smart-chat-direct-person.active{background:var(--bg2);border-color:var(--accent)}
    .smart-chat-direct-open{display:grid;place-items:center;width:28px;height:28px;flex:0 0 28px;border:1px solid var(--border);border-radius:50%;background:var(--bg2);color:var(--accent);font-size:17px;font-weight:800}
    .smart-chat-channel-back-row{display:flex;align-items:center;margin:0 0 8px}
    .smart-chat-channel-back{display:inline-flex;align-items:center;gap:5px;min-height:32px;padding:0 10px;border:1px solid var(--border);border-radius:9px;background:var(--bg2);color:var(--text2);font-size:11px;font-weight:700;cursor:pointer}
    .smart-chat-channel-back:hover{background:var(--surface2);color:var(--text)}
    .smart-chat-channel-back-row{display:flex;align-items:center;margin:0 0 8px}
    .smart-chat-channel-back{display:inline-flex;align-items:center;gap:5px;min-height:32px;padding:0 10px;border:1px solid var(--border);border-radius:9px;background:var(--bg2);color:var(--text2);font-size:11px;font-weight:700;cursor:pointer}
    .smart-chat-channel-back:hover{background:var(--surface2);color:var(--text)}
    .smart-chat-list-actions{display:flex;align-items:center;gap:5px}
    .smart-chat-list-actions>button{width:30px;height:30px;border:1px solid var(--border);border-radius:9px;background:var(--bg2);color:var(--text2);font-weight:800;cursor:pointer;display:inline-flex;align-items:center;justify-content:center}
    .smart-chat-list-actions>button:hover{background:var(--surface2);color:var(--text)}
    .smart-chat-add-btn{font-size:20px;line-height:1}
    .smart-chat-refresh-btn{font-size:15px}
    .smart-chat-composer-drawer{display:none;position:fixed;inset:0;z-index:12000;align-items:center;justify-content:center;box-sizing:border-box;margin:0;padding:calc(16px + env(safe-area-inset-top)) 16px calc(16px + env(safe-area-inset-bottom));background:rgba(7,12,22,.64);backdrop-filter:blur(5px);-webkit-backdrop-filter:blur(5px);overflow:auto;overscroll-behavior:contain}
    #adminMsgSendBtn{white-space:nowrap;min-width:max-content;padding-inline:12px;font-size:11px}
    .smart-chat-department-shell:not(.has-selection){grid-template-columns:1fr}
    .smart-chat-department-shell:not(.has-selection) .smart-chat-direct-conversation{display:none !important}
    @media(max-width:760px){#adminMsgSendBtn{font-size:10px;padding-inline:10px}}
    .smart-chat-composer-drawer.is-open{display:flex}
    .smart-chat-composer-drawer .smart-chat-admin-card{width:min(100%,720px);max-height:min(88dvh,820px);overflow-y:auto;overscroll-behavior:contain;box-shadow:0 24px 80px rgba(0,0,0,.32)}
    .smart-chat-composer-close{flex:0 0 34px;width:34px;height:34px;border:1px solid var(--border);border-radius:10px;background:var(--bg2);color:var(--text);font-size:22px;line-height:1;display:inline-flex;align-items:center;justify-content:center;cursor:pointer}
    /* The fixed composer overlay blocks background interaction; locking html/body overflow here can reset mobile scroll and shift the workspace. */
    @media(max-width:760px){.smart-chat-composer-drawer{padding:calc(10px + env(safe-area-inset-top)) 10px calc(10px + env(safe-area-inset-bottom))}.smart-chat-composer-drawer .smart-chat-admin-card{width:100%;max-height:calc(100dvh - 20px);border-radius:18px;padding:12px}#page-chat .smart-chat-announcement-add-mobile{display:inline-flex}}
    .smart-chat-composer-drawer .smart-chat-admin-card{margin:0}
    .smart-chat-announcement-add-mobile{display:none;flex:0 0 34px;width:34px;height:34px;border:1px solid var(--border);border-radius:10px;background:var(--bg2);color:var(--text);font-size:20px;line-height:1;align-items:center;justify-content:center;cursor:pointer}
    .smart-chat-conversation-list{min-height:0}
    .smart-chat-list-empty-card{margin:8px 0;padding:16px 12px;border:1px dashed var(--border);border-radius:12px;background:var(--bg2);text-align:center}
    .smart-chat-list-empty-card .icon{font-size:20px;margin-bottom:5px}
    .smart-chat-list-empty-card strong{display:block;font-size:12px}
    .smart-chat-list-empty-card small{display:block;margin-top:4px;color:var(--text2);line-height:1.45}
    .smart-chat-nav-back{
      display:inline-flex;align-items:center;justify-content:center;gap:6px;
      min-height:34px;padding:0 10px;border:1px solid var(--border);
      border-radius:9px;background:var(--bg2);color:var(--text2);
      font-size:11px;font-weight:700;flex:0 0 auto;
    }
    .smart-chat-nav-back:hover{background:var(--surface2);color:var(--text)}
    .smart-chat-nav-back span{font-size:11px}
    @media(max-width:760px){
      .smart-chat-shell{padding:10px 8px 12px}
      .smart-chat-hero{gap:8px;align-items:flex-start}
      .smart-chat-hero>div:first-of-type{min-width:0;flex:1}
      .smart-chat-hero .page-title{font-size:21px}
      .smart-chat-hero .page-subtitle{font-size:11px;line-height:1.4}
      #page-chat .smart-chat-hero{display:grid;grid-template-columns:36px minmax(0,1fr);align-items:center;column-gap:10px;row-gap:6px;min-width:0}
      #page-chat .smart-chat-nav-back{grid-column:1;grid-row:1;justify-self:start;align-self:center}
      #page-chat .smart-chat-hero>div:first-of-type{grid-column:2;grid-row:1;min-width:0}
      #page-chat .smart-chat-hero .page-title{margin:0;font-size:21px;line-height:1.25;overflow-wrap:anywhere}
      #page-chat .smart-chat-hero .page-subtitle{margin-top:4px}
      #page-chat .smart-chat-mode-switch{grid-column:1 / -1;grid-row:2;justify-self:end;display:flex;flex-wrap:wrap;justify-content:flex-end;gap:6px;position:static;max-width:100%;margin:0}
      .smart-chat-nav-back{order:-1;min-width:62px;height:34px}
      .smart-chat-mode-switch{position:sticky;top:0;z-index:5}
      .smart-chat-channel-list{scroll-snap-type:x proximity;overscroll-behavior-x:contain}
      .smart-chat-channel-card{min-width:138px;scroll-snap-align:start}
      .smart-chat-conversation{min-height:calc(100dvh - 210px)}
      .smart-chat-conversation .chat-stream{max-height:none;min-height:0;flex:1}
      .chat-composer{padding-bottom:max(8px,env(safe-area-inset-bottom))}
      .smart-chat-direct-shell{position:relative;display:block;min-height:calc(100dvh - 205px)}
      .smart-chat-direct-list{min-height:0;max-height:none;height:calc(100dvh - 205px);overflow:hidden}
      .smart-chat-direct-conversation{display:none;min-height:calc(100dvh - 205px);height:calc(100dvh - 205px)}
      .smart-chat-direct-shell.has-selection .smart-chat-direct-list{display:none}
      .smart-chat-direct-shell.has-selection .smart-chat-direct-conversation{display:flex}
      .smart-chat-direct-conversation .chat-stream{max-height:none;min-height:0;flex:1;overflow-y:auto}
      .smart-chat-direct-composer{position:sticky;bottom:0}
      .smart-chat-mobile-back{width:34px;height:34px;flex:0 0 34px}
      .smart-chat-direct-peer{gap:7px}
      .smart-chat-direct-peer>div:last-child{max-width:calc(100vw - 150px)}
      .smart-chat-conversation-head{padding:9px 10px}
      .smart-chat-verified-pill{font-size:9px}
      .smart-chat-ai-card,.smart-chat-admin-card{border-radius:12px}
      /* Fixed viewport overlay: never inherit the old drawer's content offset. */
      .smart-chat-ai-composer{position:sticky;bottom:0}
    }
    @media(max-width:380px){
      .smart-chat-nav-back span{display:none}
      .smart-chat-nav-back{min-width:36px;padding:0 8px}
      .smart-chat-hero .page-title{font-size:20px}
      .smart-chat-channel-card{min-width:128px}
    }
    /* Desktop AI workspace: balanced against School Chat, with explicit icon and type treatment. */
    #page-chat .smart-chat-ai-workspace{display:grid;grid-template-columns:248px minmax(0,1fr);align-items:stretch;gap:16px;width:min(100%,1200px);min-width:0;height:clamp(500px,calc(100dvh - 330px),650px);min-height:0;margin:0 auto}
    #page-chat .smart-chat-ai-tools{display:flex;flex-direction:column;gap:16px;min-width:0;min-height:0;padding:18px;border:1px solid var(--border);border-radius:18px;background:var(--surface);box-shadow:var(--shadow)}
    #page-chat .smart-chat-ai-tools-head{display:flex;align-items:center;gap:12px;padding-bottom:16px;border-bottom:1px solid var(--border)}
    #page-chat .smart-chat-ai-tools-head strong,#page-chat .smart-chat-ai-tools-head small{display:block;min-width:0}
    #page-chat .smart-chat-ai-tools-head strong{font-size:14px;line-height:1.35;overflow-wrap:anywhere}
    #page-chat .smart-chat-ai-tools-head small{font-size:11px;line-height:1.45;color:var(--muted);margin-top:4px}
    #page-chat .smart-chat-ai-tools-head .smart-chat-ai-icon{display:grid;place-items:center;flex:0 0 42px;width:42px;height:42px;border:1px solid color-mix(in srgb,var(--blue) 22%,var(--border));border-radius:13px;background:color-mix(in srgb,var(--blue) 10%,var(--surface));color:var(--blue)}
    #page-chat .smart-chat-ai-tools-head .smart-chat-ai-icon svg{width:23px;height:23px;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;fill:none}
    #page-chat .smart-chat-ai-tools-label{font-size:10px;font-weight:800;letter-spacing:.09em;text-transform:uppercase;color:var(--muted)}
    #page-chat .smart-chat-ai-quick-actions{display:flex;flex-direction:column;gap:10px}
    #page-chat .smart-chat-ai-quick-actions button{display:flex;align-items:center;gap:11px;width:100%;min-height:64px;padding:10px 11px;border:1px solid var(--border);border-radius:13px;background:var(--surface);color:var(--text);text-align:left;font-size:12px;font-weight:700;line-height:1.4;box-shadow:0 1px 2px rgb(15 23 42 / 4%);transition:border-color .16s ease,background .16s ease,transform .16s ease}
    #page-chat .smart-chat-ai-quick-actions button:hover{border-color:color-mix(in srgb,var(--blue) 42%,var(--border));background:color-mix(in srgb,var(--blue) 5%,var(--surface));transform:translateY(-1px)}
    #page-chat .smart-chat-ai-quick-actions button:focus-visible{outline:2px solid var(--blue);outline-offset:2px}
    #page-chat .smart-chat-ai-quick-actions button>svg{display:block;flex:0 0 36px;width:36px;height:36px;padding:8px;border:1px solid color-mix(in srgb,var(--blue) 22%,var(--border));border-radius:11px;background:color-mix(in srgb,var(--blue) 9%,var(--surface));color:var(--blue);stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;fill:none}
    #page-chat .smart-chat-ai-quick-actions button span{flex:1;min-width:0;overflow-wrap:anywhere}
    #page-chat .smart-chat-ai-quick-actions button b{flex:0 0 auto;color:var(--muted);font-size:19px;font-weight:500}
    #page-chat .smart-chat-ai-tools .smart-chat-schedule-card{margin-top:auto;display:flex;flex-direction:column;align-items:flex-start;gap:8px;padding:14px;border:1px solid var(--border);border-radius:13px;background:var(--bg2);min-width:0}
    #page-chat .smart-chat-ai-tools .smart-chat-schedule-card strong{display:block;font-size:12px;line-height:1.5;overflow-wrap:anywhere}
    #page-chat .smart-chat-ai-workspace>.smart-chat-ai-card{display:flex;flex-direction:column;min-width:0;min-height:0;height:100%;padding:0;overflow:hidden;border-radius:18px}
    #page-chat .smart-chat-ai-card .smart-chat-ai-head{flex:0 0 auto;padding:16px 18px;border-bottom:1px solid var(--border)}
    #page-chat .smart-chat-ai-card .smart-chat-ai-note{flex:0 0 auto;margin:10px 16px 0}
    #page-chat .smart-chat-ai-results{flex:1 1 auto;min-height:0;max-height:none;overflow-y:auto;padding:18px;display:flex;flex-direction:column;gap:12px}
    #page-chat .smart-chat-ai-composer{flex:0 0 auto;display:flex;gap:10px;margin:0 14px 14px;padding:8px;border:1px solid var(--border);border-radius:18px;background:var(--bg2)}
    #page-chat .smart-chat-ai-composer input{flex:1 1 auto;min-width:0;border:0;background:transparent;color:var(--text);padding:10px 12px;outline:none}
    #page-chat .smart-chat-ai-composer button{width:42px;height:42px;flex:0 0 42px;display:grid;place-items:center;border-radius:13px;background:var(--text);color:var(--bg)}
    @media(min-width:761px) and (max-width:1020px){#page-chat .smart-chat-ai-workspace{grid-template-columns:220px minmax(0,1fr);gap:12px}#page-chat .smart-chat-ai-tools{padding:13px}#page-chat .smart-chat-ai-quick-actions button{gap:8px;padding:9px;min-height:58px}}

    #page-chat .smart-chat-ai-card .smart-chat-ai-head{flex:0 0 auto;padding:16px 18px;border-bottom:1px solid var(--border)}
    #page-chat .smart-chat-ai-card .smart-chat-ai-note{flex:0 0 auto;margin:10px 16px 0}
    #page-chat .smart-chat-ai-results{flex:1 1 auto;min-height:220px;max-height:none;overflow-y:auto;padding:18px;display:flex;flex-direction:column;gap:12px}
    #page-chat .smart-chat-ai-composer{flex:0 0 auto;display:flex;gap:10px;margin:0 14px 14px;padding:8px;border:1px solid var(--border);border-radius:18px;background:var(--bg2)}
    #page-chat .smart-chat-ai-composer input{flex:1 1 auto;min-width:0;border:0;background:transparent;color:var(--text);padding:10px 12px;outline:none}
    #page-chat .smart-chat-ai-composer button{width:42px;height:42px;flex:0 0 42px;display:grid;place-items:center;border-radius:13px;background:var(--text);color:var(--bg)}
    @media(max-width:760px){
      /* Mobile AI must fill the available chat width even after the < Back action
         exits fullscreen mode. Scope layout to the page, not the fullscreen class. */
      #page-chat .smart-chat-ai-workspace{display:flex;flex-direction:column;flex:1 1 auto;width:100%;max-width:none;height:100%;min-height:0;gap:0;overflow:hidden;margin:0}
      #page-chat .smart-chat-ai-tools{display:none!important}
      /* _renderChatQuickNav hides School Chat navigation in AI mode; keep School mode intact. */
      #page-chat .smart-chat-ai-workspace>.smart-chat-ai-card{display:flex;flex:1 1 auto;width:100%;max-width:none;height:100%;min-height:0;min-width:0;border:0;border-radius:0;box-shadow:none}
      #page-chat .smart-chat-ai-card .smart-chat-ai-head{display:none}
      #page-chat .smart-chat-ai-card .smart-chat-ai-note{font-size:11px;margin:8px 10px 0}
      #page-chat .smart-chat-ai-results{flex:1 1 auto;width:100%;box-sizing:border-box;min-width:0;min-height:0;padding:12px 10px}
      #page-chat .smart-chat-ai-composer{width:auto;min-width:0;box-sizing:border-box;margin:8px 10px max(10px,env(safe-area-inset-bottom));border-radius:24px;background:var(--surface)}
    }


    #page-chat .smart-chat-ai-message{max-width:min(88%,820px);padding:12px 15px;border:1px solid var(--border);border-radius:14px;background:var(--bg2);line-height:1.65;overflow-wrap:anywhere}
    #page-chat .smart-chat-ai-message.user{align-self:flex-end;background:color-mix(in srgb,var(--blue) 13%,var(--surface));border-color:color-mix(in srgb,var(--blue) 28%,var(--border))}
    #page-chat .smart-chat-ai-message.assistant{align-self:flex-start;background:var(--surface)}
    #page-chat .smart-chat-ai-message.error{align-self:flex-start;border-color:color-mix(in srgb,var(--red) 45%,var(--border));color:var(--red)}
    #page-chat .smart-chat-ai-message p{margin:0 0 8px}
    #page-chat .smart-chat-ai-message p:last-child{margin-bottom:0}
    #page-chat .smart-chat-ai-message h1,#page-chat .smart-chat-ai-message h2,#page-chat .smart-chat-ai-message h3{font-size:1em;font-weight:800;margin:8px 0}
    #page-chat .smart-chat-ai-message ul,#page-chat .smart-chat-ai-message ol{padding-left:22px;margin:4px 0 8px}
    #page-chat .smart-chat-ai-message code{font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:.92em;padding:2px 5px;border-radius:5px;background:var(--bg2)}
    #page-chat .smart-chat-ai-message blockquote{border-left:3px solid var(--blue);padding-left:10px;color:var(--text2)}
    #page-chat .smart-chat-ai-table-wrap{max-width:100%;overflow-x:auto;margin:8px 0;border:1px solid var(--border);border-radius:10px}
    #page-chat .smart-chat-ai-table{border-collapse:collapse;width:100%;font-size:13px;min-width:320px}
    #page-chat .smart-chat-ai-table th,#page-chat .smart-chat-ai-table td{padding:9px 11px;text-align:left;vertical-align:top;border-bottom:1px solid var(--border)}
    #page-chat .smart-chat-ai-table th{font-weight:800;background:var(--bg2)}
    #page-chat .smart-chat-ai-table tr:last-child td{border-bottom:0}
    #page-chat .smart-chat-ai-typing{display:flex;align-items:center;gap:10px;min-width:150px}
    #page-chat .smart-chat-ai-typing-label{font-size:12px;color:var(--muted)}
    #page-chat .smart-chat-ai-dots{display:inline-flex;align-items:center;gap:4px}
    #page-chat .smart-chat-ai-dots i{width:6px;height:6px;border-radius:50%;background:var(--blue);animation:scAiTyping 1.1s ease-in-out infinite}
    #page-chat .smart-chat-ai-dots i:nth-child(2){animation-delay:.15s}
    #page-chat .smart-chat-ai-dots i:nth-child(3){animation-delay:.3s}
    @keyframes scAiTyping{0%,60%,100%{transform:translateY(0);opacity:.4}30%{transform:translateY(-5px);opacity:1}}
    #page-chat .sc-chat-ai-menu-title{padding:7px 10px 9px;color:var(--muted);font-size:10px;font-weight:800;letter-spacing:.08em;text-transform:uppercase}
    #page-chat .sc-chat-ai-menu-option{display:flex;align-items:center;gap:10px;width:100%;min-height:42px;padding:9px 10px;border:0;border-radius:9px;background:transparent;color:var(--text);text-align:left;font-size:12px;font-weight:650}
    #page-chat .sc-chat-ai-menu-option:hover,#page-chat .sc-chat-ai-menu-option:focus-visible{background:var(--bg2);outline:none}
    #page-chat .sc-chat-ai-menu-option .smart-chat-quick-channel-icon{display:grid;place-items:center;width:28px;height:28px;flex:0 0 28px;border:1px solid var(--border);border-radius:8px}
    #page-chat .sc-chat-ai-menu-option svg{width:15px;height:15px}
  `;
  document.head.appendChild(s);
})();

function _enterChatWorkspace() {
  const root = document.documentElement;
  if (root) root.classList.add('scms-chat-workspace');
}

function _exitChatWorkspace() {
  const root = document.documentElement;
  if (root) root.classList.remove('scms-chat-workspace');
}

function renderChat() {
  const page = document.getElementById('page-chat');
  if (!page) return;
  _enterChatWorkspace();

  page.innerHTML = `
    <div class="smart-chat-shell">
      <div class="smart-chat-hero">
        <button type="button" class="smart-chat-nav-back" onclick="_chatBackToMenu()" aria-label="${t('chat.exitChat')}" title="${t('chat.exitChat')}"><span class="smart-chat-nav-icon" aria-hidden="true">‹</span><span class="smart-chat-nav-label">${t('chat.exitChat')}</span></button>
        <div>
          <div class="page-eyebrow">${t('chat.communicationCenter')}</div>
          <h1 class="page-title">${t('chat.schoolChat')}</h1>
          <p class="page-subtitle">${t('chat.schoolCommunicationDesc')}</p>
        </div>
        <div class="smart-chat-mode-switch" role="tablist" aria-label="${esc(t('chat.switchChatMode'))}">
        <button class="${_chatMode === 'school' ? 'active' : ''}" onclick="switchChatMode('school')" role="tab" aria-selected="${_chatMode === 'school'}">${_chatIcon('users')} ${t('chat.schoolChat')}</button>
        <button class="${_chatMode === 'ai' ? 'active' : ''}" onclick="switchChatMode('ai')" role="tab" aria-selected="${_chatMode === 'ai'}">${_chatIcon('bot')} ${t('chat.aiAssistant')}</button>
      </div>
      </div>
      <header class="sc-chat-topbar" aria-label="${esc(t('chat.communicationCenter'))}">
        <button type="button" class="sc-chat-top-action" onclick="_chatBackToMenu()" aria-label="${esc(t('chat.exitChat'))}" title="${esc(t('chat.exitChat'))}">
          <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m15 18-6-6 6-6"/></svg>
        </button>
        <button type="button" class="sc-chat-mode-pill" onclick="switchChatMode(_chatMode === 'school' ? 'ai' : 'school')" aria-label="${esc(t('chat.switchChatMode'))}" title="${esc(t('chat.switchChatMode'))}">
          ${_chatMode === 'school' ? _chatIcon('users') + esc(t('chat.schoolChat')) : _chatIcon('bot') + esc(t('chat.aiAssistant'))}
        </button>
        <button type="button" class="sc-chat-top-action" onclick="_toggleChatTypeMenu()" aria-label="${esc(t('chat.manageChatTypes'))}" title="${esc(t('chat.manageChatTypes'))}" aria-haspopup="menu" aria-controls="scChatTypeMenu" aria-expanded="${_chatTypeMenuOpen ? 'true' : 'false'}">
          <svg viewBox="0 0 24 24" width="21" height="21" fill="currentColor" aria-hidden="true"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></svg>
        </button>
        <div id="scChatTypeMenu" class="sc-chat-type-menu" role="menu" aria-label="${esc(t('chat.manageChatTypes'))}" ${_chatTypeMenuOpen ? '' : 'hidden'}>${_chatTypeMenuMarkup()}</div>
      </header>
      <div class="sc-chat-workspace-content">
        <nav id="smartChatQuickNav" class="smart-chat-quick-nav" aria-label="${esc(t('chat.schoolChat'))}"></nav>
        <div id="smartChatModeBody"></div>
      </div>
    </div>`;

  _renderChatMode();
  if (_chatMode === 'school') _refreshChatChannelUnreadCounts();
}

window._chatBackToMenu = function() {
  const isMobileWorkspace = typeof window.matchMedia === 'function'
    && window.matchMedia('(max-width: 760px)').matches;
  // Desktop retains the normal SCMS header/sidebar and never uses this control.
  if (!isMobileWorkspace) return;
  const root = document.documentElement;
  const isFullscreen = !!root?.classList.contains('scms-chat-workspace');
  try {
    if (isFullscreen) {
      // Fullscreen ‹ returns to the ordinary Chat page with the app chrome restored.
      _exitChatWorkspace();
      // Restore the standard mobile app shell with its menu control available.
      // Keep the drawer closed so it does not overlay and block the reverse toggle.
      if (typeof closeSidebar === 'function') closeSidebar();
    } else {
      // The compact › control re-enters fullscreen without navigating away from Chat.
      if (typeof closeSidebar === 'function') closeSidebar();
      _enterChatWorkspace();
    }
    const icon = document.querySelector('#page-chat .smart-chat-nav-back .smart-chat-nav-icon');
    if (icon) icon.textContent = root?.classList.contains('scms-chat-workspace') ? '‹' : '›';
    const control = document.querySelector('#page-chat .smart-chat-nav-back');
    if (control) {
      const label = root?.classList.contains('scms-chat-workspace') ? t('chat.exitChat') : t('chat.schoolChat');
      control.setAttribute('aria-label', label);
      control.setAttribute('title', label);
    }
  } catch (e) {
    console.warn('[chat] mobile fullscreen toggle failed', e);
  }
};

window.switchChatMode = function(mode) {
  _chatMode = mode === 'ai' ? 'ai' : 'school';
  try { localStorage.setItem('scms_chat_mode', _chatMode); } catch (_) {}
  _chatTypeMenuOpen = false;
  document.querySelectorAll('.smart-chat-mode-switch button').forEach((button, index) => {
    button.classList.toggle('active', (_chatMode === 'school' && index === 0) || (_chatMode === 'ai' && index === 1));
  });
  _renderChatQuickNav();
  _renderChatMode();
  if (_chatMode === 'school') _refreshChatChannelUnreadCounts();
  const menu = document.getElementById('scChatTypeMenu');
  if (menu) menu.hidden = true;
  document.querySelectorAll('.sc-chat-top-action[aria-haspopup="menu"]').forEach(b => b.setAttribute('aria-expanded','false'));
  const pill = document.querySelector('.sc-chat-mode-pill');
  if (pill) pill.innerHTML = (_chatMode === 'school' ? _chatIcon('users') + esc(t('chat.schoolChat')) : _chatIcon('bot') + esc(t('chat.aiAssistant')));
};
function _closeChatTypeMenu() {
  _chatTypeMenuOpen = false;
  const menu = document.getElementById('scChatTypeMenu');
  if (menu) menu.hidden = true;
  document.querySelectorAll('.sc-chat-top-action[aria-haspopup="menu"]').forEach(button => button.setAttribute('aria-expanded', 'false'));
}

function _bindChatTypeMenuDismissHandlers() {
  if (window.__scChatTypeMenuDismissBound) return;
  window.__scChatTypeMenuDismissBound = true;
  document.addEventListener('pointerdown', event => {
    if (!_chatTypeMenuOpen) return;
    const menu = document.getElementById('scChatTypeMenu');
    const trigger = document.querySelector('#page-chat .sc-chat-top-action[aria-haspopup="menu"]');
    if (menu?.contains(event.target) || trigger?.contains(event.target)) return;
    _closeChatTypeMenu();
  }, true);
  document.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || !_chatTypeMenuOpen) return;
    _closeChatTypeMenu();
    document.querySelector('#page-chat .sc-chat-top-action[aria-haspopup="menu"]')?.focus();
  });
}

window._toggleChatTypeMenu = function() {
  _bindChatTypeMenuDismissHandlers();
  _chatTypeMenuOpen = !_chatTypeMenuOpen;
  const menu = document.getElementById('scChatTypeMenu');
  if (menu) { menu.innerHTML = _chatTypeMenuMarkup(); menu.hidden = !_chatTypeMenuOpen; }
  document.querySelectorAll('.sc-chat-top-action[aria-haspopup="menu"]').forEach(b => b.setAttribute('aria-expanded', String(_chatTypeMenuOpen)));
};
function _chatTypeMenuMarkup() {
  if (_chatMode === 'ai') {
    const actions = [
      {id:'today',label:t('chat.todaySchedule')},
      {id:'task',label:t('chat.scheduleTask')},
      {id:'timetable',label:t('chat.checkTimetable')},
      {id:'tomorrow',label:t('chat.planTomorrow')}
    ];
    return '<div class="sc-chat-ai-menu-title">' + esc(t('chat.aiAssistant')) + '</div>' +
      actions.map(action => '<button type="button" class="sc-chat-ai-menu-option" role="menuitem" onclick="_runAiQuickAction(\'' + action.id + '\')"><span class="smart-chat-quick-channel-icon" aria-hidden="true">' + _chatIcon('calendar') + '</span><span>' + esc(action.label) + '</span></button>').join('');
  }
  const hidden = _chatQuickNavChannels().filter(c => _chatVisibleTypes[c.id] === false);
  if (!hidden.length) return '<div class="sc-chat-type-empty">' + esc(t('chat.allChatTypesVisible')) + '</div>';
  return hidden.map(c => '<div class="sc-chat-type-row" role="none">' +
    '<button type="button" class="sc-chat-type-option" role="menuitem" onclick="_openHiddenChatType(\'' + c.id + '\')">' +
    '<span class="smart-chat-quick-channel-icon" aria-hidden="true">' + c.icon + '</span><span class="sc-chat-type-copy"><strong>' + esc(c.name) + '</strong><small>' + esc(t('chat.openChatType')) + '</small></span></button>' +
    '<button type="button" class="sc-chat-type-enable" role="menuitem" onclick="_showChatType(\'' + c.id + '\')" aria-label="' + esc(t('chat.showTabOnBar')) + ' ' + esc(c.name) + '" title="' + esc(t('chat.showTabOnBar')) + '">＋</button></div>').join('');
}
window._openHiddenChatType = function(id) {
  if (!_chatQuickNavChannels().some(channel => channel.id === id) || _chatVisibleTypes[id] !== false) return;
  _chatTypeMenuOpen = false;
  const menu = document.getElementById('scChatTypeMenu');
  if (menu) { menu.hidden = true; menu.innerHTML = _chatTypeMenuMarkup(); }
  document.querySelectorAll('.sc-chat-top-action[aria-haspopup="menu"]').forEach(button => button.setAttribute('aria-expanded', 'false'));
  switchChatChannel(id);
};
window._hideChatType = function(id) {
  if (typeof window.matchMedia !== 'function' || !window.matchMedia('(max-width: 760px)').matches) return;
  if (!Object.prototype.hasOwnProperty.call(_chatVisibleTypes, id)) return;
  _chatVisibleTypes[id] = false;
  try { localStorage.setItem('scms_chat_visible_types', JSON.stringify(_chatVisibleTypes)); } catch (_) {}
  if (id === 'announcements' && _announcementComposerOpen) window._toggleAnnouncementComposer(false);
  if (_chatChannel === id) _chatChannel = _chatQuickNavChannels().find(c => _chatVisibleTypes[c.id] !== false)?.id || 'staff';
  _renderChatQuickNav(); _renderChatMode();
  const menu = document.getElementById('scChatTypeMenu'); if (menu) menu.innerHTML = _chatTypeMenuMarkup();
};
window._showChatType = function(id) {
  if (typeof window.matchMedia !== 'function' || !window.matchMedia('(max-width: 760px)').matches) return;
  if (!Object.prototype.hasOwnProperty.call(_chatVisibleTypes, id)) return;
  _chatVisibleTypes[id] = true;
  try { localStorage.setItem('scms_chat_visible_types', JSON.stringify(_chatVisibleTypes)); } catch (_) {}
  _chatTypeMenuOpen = false;
  const menu = document.getElementById('scChatTypeMenu'); if (menu) { menu.hidden = true; menu.innerHTML = _chatTypeMenuMarkup(); }
  _renderChatQuickNav();
  if (_chatMode === 'school') switchChatChannel(id);
};
window._chooseChatType = function(mode) { window.switchChatMode(mode); };

function _chatQuickNavChannels() {
  return [
    { id:'staff', name:t('chat.allStaff'), icon:'👥' },
    // Official notices are a high-priority school-wide workflow, not a buried secondary channel.
    { id:'announcements', name:t('chat.officialAnnouncements'), icon:'📢' },
    { id:'direct', name:t('chat.directMessages'), icon:'👤' },
    { id:'departments', name:t('chat.departmentGrade'), icon:'📚' },
    { id:'tickets', name:t('chat.workspace.tickets'), icon:'🎫' },
    { id:'events', name:t('chat.workspace.groups'), icon:'🗂️' }
  ];
}

function _renderChatQuickNav() {
  const nav = document.getElementById('smartChatQuickNav');
  if (!nav) return;
  nav.hidden = _chatMode !== 'school';
  nav.setAttribute('aria-label', t('chat.schoolChat'));
  const channels = _chatQuickNavChannels();
  const isMobile = typeof window.matchMedia === 'function' && window.matchMedia('(max-width: 760px)').matches;
  // Tab visibility is a mobile space-saving preference only. Desktop always shows every channel.
  const visible = isMobile ? channels.filter(c => _chatVisibleTypes[c.id] !== false) : channels;
  if (!visible.length) { nav.innerHTML = ''; return; }
  nav.innerHTML = '<div class="smart-chat-quick-nav-track" role="group">' +
    visible.map(c => {
      const count = _chatUnreadCount(c.id);
      const active = c.id === _chatChannel;
      const countLabel = count > 0 ? ' aria-label="' + esc(t('chat.unreadMessages')) + ': ' + count + '"' : ' aria-hidden="true"';
      return '<div class="smart-chat-quick-channel-wrap"><button type="button" class="smart-chat-quick-channel' + (active ? ' active' : '') + '" data-chat-quick-channel="' + c.id + '" aria-pressed="' + (active ? 'true' : 'false') + '" onclick="switchChatChannel(\'' + c.id + '\')">' +
        '<span class="smart-chat-quick-channel-icon" aria-hidden="true">' + c.icon + '</span>' +
        '<span class="smart-chat-quick-channel-name">' + esc(c.name) + '</span>' +
        '<span class="smart-chat-quick-channel-count' + (count > 0 ? ' has-unread' : '') + '"' + countLabel + '>' + (count > 0 ? (count > 99 ? '99+' : count) : '') + '</span>' +
      '</button><button type="button" class="smart-chat-quick-channel-hide" onclick="_hideChatType(\'' + c.id + '\')" aria-label="' + esc(t('chat.hideTab')) + ' ' + esc(c.name) + '" title="' + esc(t('chat.hideTab')) + '">×</button></div>';
    }).join('') + '</div>';
  // Keep the selected channel visible after switching; mobile users should never
  // land on the first tab while a different workspace is active.
  requestAnimationFrame(() => {
    const active = nav.querySelector('.smart-chat-quick-channel.active');
    if (active) active.scrollIntoView({block:'nearest',inline:'center',behavior:'auto'});
  });
}

function _chatUnreadCount(channel) {
  let rows = [];
  if (channel === 'direct' && typeof _directConversations !== 'undefined') rows = _directConversations;
  if (channel === 'tickets' && typeof _inquiryTickets !== 'undefined') rows = _inquiryTickets;
  if (channel === 'events' && typeof _chatGroups !== 'undefined') rows = _chatGroups;
  if (channel === 'announcements') rows = Array.isArray(window._chatAnnouncements) ? window._chatAnnouncements : [];
  if (channel === 'announcements') return rows.filter(item => !item?.read_at).length;
  return rows.reduce((total, item) => total + Math.max(0, Number(item?.unread_count) || 0), 0);
}

function _renderChatChannelUnreadBadges() {
  if (_chatMode !== 'school') return;
  for (const channel of ['direct', 'tickets', 'events', 'announcements']) {
    const badges = document.querySelectorAll('[data-chat-unread-for="' + channel + '"]');
    const count = _chatUnreadCount(channel);
    badges.forEach(badge => {
      badge.classList.toggle('has-unread', count > 0);
      badge.textContent = count > 0 ? (count > 99 ? '99+' : String(count)) : (badge.classList.contains('smart-chat-channel-trailing') ? '›' : '');
      if (count > 0) {
        badge.setAttribute('aria-hidden', 'false');
        badge.setAttribute('aria-label', t('chat.unreadMessages') + ': ' + count);
      } else {
        badge.setAttribute('aria-hidden', badge.classList.contains('smart-chat-quick-channel-count') ? 'true' : 'false');
        badge.removeAttribute('aria-label');
      }
    });
  }
}

window._invalidateChatUnreadRefresh = function() {
  // A read receipt has newer authoritative state than any unread-count refresh
  // that began before it. Ignore those pending responses and repaint local state.
  _chatUnreadRefreshRequest++;
  _renderChatChannelUnreadBadges();
  _renderChatTabUnreadBadge();
  _renderChatQuickNav();
};

function _renderChatTabUnreadBadge() {
  const badge = document.getElementById('chatTabUnreadBadge');
  if (!badge) return;
  const total = ['direct', 'tickets', 'events', 'announcements']
    .reduce((sum, channel) => sum + _chatUnreadCount(channel), 0);
  badge.hidden = total <= 0;
  badge.textContent = total > 99 ? '99+' : String(total);
  const nav = document.querySelector('[data-testid="nav-chat"]');
  if (nav && total > 0) nav.setAttribute('aria-label', t('tab.chat') + ', ' + total + ' ' + t('chat.unreadMessages'));
  else if (nav) nav.removeAttribute('aria-label');
}

async function _refreshChatChannelUnreadCounts() {
  if (_chatMode !== 'school' || !window.API) return;
  const requestToken = ++_chatUnreadRefreshRequest;
  const requests = [
    ['direct', 'getDirectConversations'],
    ['tickets', 'getInquiryTickets'],
    ['announcements', 'getStaffAnnouncements'],
    ['events', 'getChatGroups']
  ];
  await Promise.allSettled(requests.map(async ([channel, method]) => {
    if (typeof API[method] !== 'function') return;
    const rows = channel === 'announcements' ? await API[method](50) : await API[method]();
    if (requestToken !== _chatUnreadRefreshRequest || !Array.isArray(rows)) return;
    if (channel === 'direct') _directConversations = rows;
    else if (channel === 'tickets') _inquiryTickets = rows;
    else if (channel === 'announcements') window._chatAnnouncements = rows;
    else if (channel === 'events' && typeof _chatGroups !== 'undefined') _chatGroups = rows;
  }));
  if (requestToken !== _chatUnreadRefreshRequest) return;
  _renderChatChannelUnreadBadges();
  _renderChatTabUnreadBadge();
}

function _renderChatMode() {
  const root = document.getElementById('smartChatModeBody');
  if (!root) return;
  _renderChatQuickNav();
  if (_chatMode === 'ai') {
    root.innerHTML = `
      <div class="smart-chat-ai-workspace">
        <aside class="smart-chat-ai-tools" aria-label="${esc(t('chat.aiAssistant'))}">
          <div class="smart-chat-ai-tools-head"><span class="smart-chat-ai-icon">${_chatIcon('bot')}</span><div><strong>${t('chat.aiAssistant')}</strong><small>${t('chat.aiOperations')}</small></div></div>
          <div class="smart-chat-ai-tools-label">${t('chat.schedule')}</div>
          <div class="smart-chat-ai-quick-actions">
            <button type="button" onclick="_runAiQuickAction('today')">${_chatIcon('calendar')}<span>${t('chat.todaySchedule')}</span><b>›</b></button>
            <button type="button" onclick="_runAiQuickAction('task')">${_chatIcon('checklist')}<span>${t('chat.scheduleTask')}</span><b>›</b></button>
            <button type="button" onclick="_runAiQuickAction('timetable')">${_chatIcon('clock')}<span>${t('chat.checkTimetable')}</span><b>›</b></button>
            <button type="button" onclick="_runAiQuickAction('tomorrow')">${_chatIcon('sunrise')}<span>${t('chat.planTomorrow')}</span><b>›</b></button>
          </div>
          <div class="smart-chat-schedule-card"><div><span class="smart-chat-kicker">${t('chat.schedule')}</span><strong>${t('chat.aiScheduleHint')}</strong></div><span class="smart-chat-schedule-chip">${t('chat.previewFlow')}</span></div>
        </aside>
        <section class="smart-chat-ai-card">
          <div class="smart-chat-ai-head"><div class="smart-chat-ai-icon">${_chatIcon('bot')}</div><div><strong>${t('chat.aiAssistant')}</strong><span>${t('chat.aiOperations')}</span></div></div>
          <div class="smart-chat-ai-note" id="aiChatStatus" role="status">AI connection is being prepared. Requests require your active SCMS web session.</div>
          <div id="aiChatResults" class="smart-chat-ai-results" aria-live="polite"></div>
          <div class="smart-chat-ai-composer">
            <input id="aiChatInput" placeholder="${t('chat.aiPlaceholder')}" onkeydown="if(event.key==='Enter'&&!event.shiftKey){event.preventDefault();_aiPrompt(this.value)}">
            <button type="button" onclick="_aiPrompt(document.getElementById('aiChatInput')?.value)">${_chatIcon('send')}</button>
          </div>
        </section>
      </div>`;
    return;
  }

  // Put the highest-frequency staff workflows first; All Staff remains the default.
  const channels = _chatQuickNavChannels().map(c => ({
    ...c,
    sub: ({
      staff:t('chat.staffGeneral'),
      direct:t('chat.privateStaffChat'),
      departments:t('chat.classDepartmentChannels'),
      announcements:t('chat.officialNotices'),
      tickets:t('chat.studentParentConversations'),
      events:t('chat.temporaryWorkGroups')
    })[c.id]
  }));
  const visible = channels;
  if (!visible.some(c => c.id === _chatChannel)) _chatChannel = 'staff';

  if (_chatChannel === 'direct') {
    root.innerHTML = _renderDirectWorkspace();
    _loadDirectWorkspace();
    return;
  }

  if (_chatChannel === 'announcements') {
    root.innerHTML = _renderAnnouncementWorkspace();
    _loadAnnouncementWorkspace();
    if (window.APP?.is_admin) setTimeout(() => _loadAdminRecipientPreview(), 0);
    return;
  }

  if (_chatChannel === 'departments' && typeof _renderDepartmentWorkspace === 'function') { root.innerHTML = _renderDepartmentWorkspace(); _loadDepartmentWorkspace(); return; }

  if (_chatChannel === 'tickets') {
    root.innerHTML = _renderInquiryWorkspace();
    _loadInquiryTickets();
    return;
  }

  if (_chatChannel === 'events' && typeof _renderGroupWorkspace === 'function') {
    _renderGroupWorkspace();
    return;
  }

  root.innerHTML = `
    <div class="smart-chat-school-grid">
      <aside class="smart-chat-channel-list">
        <div class="smart-chat-list-title">${t('chat.schoolChat')}</div>
        ${visible.map(c => `
          <button data-testid="chat-channel-${c.id}" class="smart-chat-channel-card ${c.id === _chatChannel ? 'active' : ''}" aria-current="${c.id === _chatChannel ? 'page' : 'false'}" onclick="switchChatChannel('${esc(c.id)}')">
            <span class="smart-chat-channel-icon">${c.icon}</span>
            <span><strong>${esc(c.name)}</strong><small>${esc(c.sub)}</small></span>
            <b class="smart-chat-channel-trailing" data-chat-unread-for="${c.id}">›</b>
          </button>`).join('')}
      </aside>
      <section class="smart-chat-conversation">
        <div class="smart-chat-conversation-head">
          <div><strong>${esc(channels.find(c=>c.id===_chatChannel)?.name || t('chat.schoolChat'))}</strong><small>${esc(channels.find(c=>c.id===_chatChannel)?.sub || '')}</small></div>
          <span class="smart-chat-verified-pill">${t('chat.verifiedStaffOnly')}</span>
        </div>
        <div class="chat-stream" id="chatStream">${skeletonCards(2)}</div>
        <form class="chat-composer" id="chatComposer" onsubmit="return sendChat(event)">
          <textarea id="chatInput" placeholder="${_chatChannel === 'staff' ? esc(t('chat.ph')) : esc(t('chat.channelNotConnected'))}" rows="1" ${_chatChannel === 'staff' ? '' : 'disabled'} oninput="_autoGrowChatInput(this)" onkeydown="_chatKeydown(event)"></textarea>
          <button type="submit" class="chat-send-btn" id="chatSendBtn" ${_chatChannel === 'staff' ? '' : 'disabled'}>${_chatChannel === 'staff' ? _chatIcon('send') : t('chat.preview')}</button>
        </form>
      </section>
    </div>`;
  _loadChatMessages();
  setTimeout(() => {
    _refreshAdminComposerPreview();
    if (window.APP?.is_admin) _loadAdminRecipientPreview();
  }, 0);
}


function _renderInquiryWorkspace() {
  return _chatChannelBack(t('chat.schoolChat')) + `
    <div class="smart-chat-direct-shell smart-chat-inquiry-shell${_inquiryTicketId ? " has-selection" : ""}">
      <aside class="smart-chat-direct-list">
        <div class="smart-chat-direct-list-head"><div><div class="smart-chat-kicker">${t('chat.inquiry')}</div><strong>${t('chat.workspace.tickets')}</strong></div><button type="button" onclick="_loadInquiryTickets()" title="${t('chat.refresh')}">↻</button></div>
        <div class="smart-chat-directory-title">${t('chat.inquiryDescription')}</div>
        <div id="inquiryTicketList" class="smart-chat-conversation-list"></div>
        <button type="button" class="btn-secondary" onclick="_newInquiryTicket()">＋ ${t('chat.newTicket')}</button>
      </aside>
      <section class="smart-chat-direct-conversation">
        <div id="inquiryTicketHead" class="smart-chat-conversation-head"><div><strong>${t('chat.selectTicket')}</strong><small>${t('chat.authorizedTicketAccess')}</small></div><span class="smart-chat-verified-pill">${t('chat.schoolIsolated')}</span></div>
        <div id="inquiryMessageStream" class="chat-stream smart-chat-direct-stream"><div class="chat-empty"><div class="chat-empty-icon">🎫</div><div class="chat-empty-title">${t('chat.workspace.tickets')}</div><div class="chat-empty-sub">${t('chat.createOrSelectTicket')}</div></div></div>
        <form class="chat-composer smart-chat-direct-composer" onsubmit="return _sendInquiryFromComposer(event)">
          <textarea id="inquiryChatInput" placeholder="${t('chat.selectTicketDots')}" rows="1" disabled oninput="_autoGrowChatInput(this)" onkeydown="_inquiryKeydown(event)"></textarea>
          <button type="submit" class="chat-send-btn" id="inquirySendBtn" disabled>${_chatIcon('send')}</button>
        </form>
      </section>
    </div>`;
}

let _inquiryTickets=[], _inquiryTicketId=null, _inquiryCurrentTicket=null, _inquiryDraft=null, _inquiryOpenRequest=0;
function _renderInquiryTicketList(){
  const box=document.getElementById('inquiryTicketList'); if(!box)return;
  const unreadTitle=t('chat.unreadMessages');
  box.innerHTML=_inquiryTickets.length?_inquiryTickets.map(item=>{
    const unread=Number(item.unread_count)>0?'<b class="smart-chat-unread" title="'+unreadTitle+'">'+esc(item.unread_count)+'</b>':'<b>›</b>';
    return `<button class="smart-chat-channel-card ${Number(item.id)===Number(_inquiryTicketId)?'active':''}" onclick="_openInquiryTicket(${Number(item.id)})"><span class="smart-chat-channel-icon">🎫</span><span><strong>${esc(item.subject)}</strong><small>${esc(item.status)} · ${esc(item.priority)}</small></span>${unread}</button>`;
  }).join(''):'<div class="smart-chat-list-empty-card"><div class="icon">🎫</div><strong>'+t('chat.noInquiryTickets')+'</strong><small>'+t('chat.createTicketHint')+'</small></div>';
}
async function _loadInquiryTickets(){
  // Keep the last successful ticket list visible while the refresh is pending.
  if(_inquiryTickets.length)_renderInquiryTicketList();
  try{
    _inquiryTickets=await API.getInquiryTickets();
    _renderInquiryTicketList();
    if(_inquiryTicketId) await _openInquiryTicket(_inquiryTicketId);
   }catch(e){const box=document.getElementById('inquiryTicketList');if(box&&!_inquiryTickets.length)box.innerHTML=`<div class="chat-error"><div>🎫</div><div>${t('chat.loadTicketsFailed')}</div><button type="button" class="btn-secondary" onclick="_loadInquiryTickets()">${t('chat.retry')}</button></div>`;}
}
async function _openInquiryTicket(id){
  const requestedId=Number(id);
  if(!Number.isFinite(requestedId)||requestedId<=0)return;
  const requestToken=++_inquiryOpenRequest;
  _inquiryTicketId=requestedId;_inquiryCurrentTicket=null;
  const shell=document.querySelector('.smart-chat-inquiry-shell');if(shell)shell.classList.add('has-selection');
  const h=document.getElementById('inquiryTicketHead'), s=document.getElementById('inquiryMessageStream'), input=document.getElementById('inquiryChatInput'), btn=document.getElementById('inquirySendBtn');
  if(h)h.innerHTML=`<div><strong>${t('chat.loading')}</strong><small>${t('chat.authorizedTicketAccess')}</small></div><span class="smart-chat-verified-pill">${t('chat.schoolIsolated')}</span>`;
  if(s)s.innerHTML=`<div class="chat-empty-sub">${t('chat.loading')}</div>`;
  if(input){input.disabled=true;input.placeholder=t('chat.loading');}
  if(btn)btn.disabled=true;
  let r=null;
  try{r=await API.openInquiryTicket(requestedId);}catch(_){}
  if(requestToken!==_inquiryOpenRequest||document.getElementById('inquiryTicketHead')!==h)return;
  if(!r?.ok||!r.ticket){
    _inquiryCurrentTicket=null;
    if(h)h.innerHTML=`<div><strong>${t('chat.openFailed')}</strong><small>${t('chat.authorizedTicketAccess')}</small></div><span class="smart-chat-verified-pill">${t('chat.schoolIsolated')}</span>`;
    if(s)s.innerHTML=`<div class="chat-error"><div>🎫</div><div>${t('chat.openFailed')}</div><button type="button" class="btn-secondary" onclick="_openInquiryTicket(${requestedId})">${t('chat.retry')}</button></div>`;
    if(input){input.disabled=true;input.placeholder=t('chat.selectTicketDots');}
    if(btn)btn.disabled=true;
    return;
  }
  _inquiryCurrentTicket=r.ticket;
  const adminControls=window.APP?.is_admin?`<div class="smart-chat-inquiry-admin"><label>${t('chat.status')} <select id="inquiryStatusSelect" onchange="_updateInquiryTicket()"><option value="OPEN">${t('chat.statusOpen')}</option><option value="ASSIGNED">${t('chat.statusAssigned')}</option><option value="IN_PROGRESS">${t('chat.statusInProgress')}</option><option value="WAITING">${t('chat.statusWaiting')}</option><option value="RESOLVED">${t('chat.statusResolved')}</option><option value="CLOSED">${t('chat.statusClosed')}</option></select></label><label>${t('chat.assignee')} <select id="inquiryAssigneeSelect" onchange="_updateInquiryTicket()"><option value="">${t('chat.unassigned')}</option></select></label></div>`:'';
  if(h)h.innerHTML=`<div class="smart-chat-direct-peer"><button type="button" class="smart-chat-mobile-back" onclick="_clearInquirySelection()" aria-label="${t('chat.backToInquiryTickets')}">‹</button><span class="smart-chat-direct-avatar large" aria-hidden="true">🎫</span><div><strong>${esc(r.ticket.subject)}</strong><small>${esc(r.ticket.status)} · ${esc(r.ticket.priority)}${r.ticket.student_id?' · '+t('chat.studentLabel')+' '+esc(r.ticket.student_id):''}</small></div></div><span class="smart-chat-verified-pill">${t('chat.authorized')}</span>${adminControls}`;
  if(window.APP?.is_admin){
    const ss=document.getElementById('inquiryStatusSelect'), aa=document.getElementById('inquiryAssigneeSelect');
    if(ss)ss.value=r.ticket.status;
    if(aa){
      const staff=_verifiedStaffList();
      aa.innerHTML=`<option value="">${t('chat.unassigned')}</option>`+staff.map(t=>`<option value="${esc(t.teacher_id)}">${esc(t.teacher_name||t.name||t.teacher_id)}</option>`).join('');
      if(r.ticket.assigned_teacher_id)aa.value=r.ticket.assigned_teacher_id;
    }
  }
  if(s)s.innerHTML=(r.messages||[]).map(m=>`<div class="chat-bubble-row"><div class="chat-bubble"><strong>${esc(m.sender_teacher_name)}</strong><div>${esc(m.body).replace(/\n/g,'<br>')}</div><small>${esc(m.created_at||'')}</small></div></div>`).join('')||`<div class="chat-empty-sub">${t('chat.noMessages')}</div>`;
  if(input){input.disabled=r.ticket.status==='CLOSED';input.placeholder=input.disabled?t('chat.ticketClosed'):t('chat.writeReply');}
  if(btn)btn.disabled=input?.disabled||!_inquiryTicketId;
  if(window.API?.markInquiryRead){
    try{
      const readResult=await API.markInquiryRead(requestedId);
      if(requestToken!==_inquiryOpenRequest||document.getElementById('inquiryTicketHead')!==h)return;
      if(readResult?.ok===true){
        const item=_inquiryTickets.find(t=>Number(t.id)===requestedId);
        if(item)item.unread_count=0;
        _renderInquiryTicketList();
        window._invalidateChatUnreadRefresh?.();
      }
    }catch(_){ /* preserve unread state when the read receipt fails */ }
  }
}
window._clearInquirySelection=function(){_inquiryOpenRequest++;_inquiryTicketId=null;_inquiryCurrentTicket=null;const shell=document.querySelector('.smart-chat-inquiry-shell');if(shell)shell.classList.remove('has-selection');const h=document.getElementById('inquiryTicketHead');if(h)h.innerHTML=`<div><strong>${t('chat.selectTicket')}</strong><small>${t('chat.authorizedTicketAccess')}</small></div><span class="smart-chat-verified-pill">${t('chat.schoolIsolated')}</span>`;const s=document.getElementById('inquiryMessageStream');if(s)s.innerHTML=`<div class="chat-empty"><div class="chat-empty-icon">🎫</div><div class="chat-empty-title">${t('chat.selectTicket')}</div><div class="chat-empty-sub">${t('chat.createOrSelectTicket')}</div></div>`;const i=document.getElementById('inquiryChatInput');if(i){i.disabled=true;i.placeholder=t('chat.selectTicketDots');}const b=document.getElementById('inquirySendBtn');if(b)b.disabled=true;_renderInquiryTicketList();};

async function _updateInquiryTicket(){
  if(!window.APP?.is_admin||!_inquiryTicketId)return;
  const status=document.getElementById('inquiryStatusSelect')?.value||null;
  const assignee=document.getElementById('inquiryAssigneeSelect')?.value||null;
  try{
    const r=await API.updateInquiryTicket(_inquiryTicketId,status,assignee||null);
    if(r?.ok){await _loadInquiryTickets();await _openInquiryTicket(_inquiryTicketId);}
    else showToast(t('chat.ticketUpdateFailed'));
  }catch(e){
    showToast(t('chat.ticketUpdateFailed'));
  }
}
async function _sendInquiryFromComposer(e){
  e?.preventDefault?.();
  const input=document.getElementById('inquiryChatInput'), btn=document.getElementById('inquirySendBtn');
  const body=input?.value.trim(), ticketId=_inquiryTicketId;
  if(!ticketId||!body||!input||!btn||input.disabled)return false;
  btn.disabled=true; input.disabled=true;
  try{
    const r=await API.sendInquiryMessage(ticketId,body);
    if(!r?.ok)throw new Error(r?.error||'inquiry_send_failed');
    input.value=''; input.style.height='auto';
    await _openInquiryTicket(ticketId); await _loadInquiryTickets();
  }catch(e){showToast(t('chat.messageSendFailed'));}
  finally{
    if(input)input.disabled=_inquiryCurrentTicket?.status==='CLOSED'||!_inquiryTicketId;
    if(btn)btn.disabled=!!input?.disabled||!_inquiryTicketId;
  }
  return false;
}
window._inquiryKeydown=function(ev){if(ev.key==='Enter'&&!ev.shiftKey){ev.preventDefault();_sendInquiryFromComposer(ev);}};
function _closeInquiryDraft(){_inquiryDraft=null;document.getElementById('inquiryDraftOverlay')?.remove();}
function _renderInquiryDraft(){
  if(!window.APP?.currentPage||_chatChannel!=='tickets')return;
  document.getElementById('inquiryDraftOverlay')?.remove();
  const overlay=document.createElement('div');
  overlay.id='inquiryDraftOverlay';
  overlay.className='smart-chat-group-modal-overlay smart-chat-inquiry-modal-overlay';
  overlay.innerHTML=`<section class="smart-chat-group-modal" role="dialog" aria-modal="true" aria-labelledby="inquiryDraftTitle">
    <header class="smart-chat-group-modal-head"><div><div class="smart-chat-kicker">${t('chat.inquiry')}</div><h2 id="inquiryDraftTitle">${t('chat.newTicket')}</h2><p>${t('chat.createOrSelectTicket')}</p></div><button type="button" class="smart-chat-group-modal-close" data-close-ticket-modal aria-label="${t('chat.cancel')}">×</button></header>
    <form id="inquiryDraftForm" class="smart-chat-inquiry-form smart-chat-group-form">
      <label><span class="smart-chat-field-label">${t('chat.subject')}</span><input id="inquiryDraftSubject" name="subject" maxlength="160" required placeholder="${t('chat.whatNeedsAttention')}"></label>
      <label><span class="smart-chat-field-label">${t('chat.priority')}</span><select id="inquiryDraftPriority" name="priority"><option value="NORMAL">${t('chat.priorityNormal')}</option><option value="LOW">${t('chat.priorityLow')}</option><option value="HIGH">${t('chat.priorityHigh')}</option><option value="URGENT">${t('chat.priorityUrgent')}</option></select></label>
      <label><span class="smart-chat-field-label">${t('chat.studentId')} <small class="smart-chat-field-note">${t('chat.optionalSameSchool')}</small></span><input id="inquiryDraftStudent" name="studentId" maxlength="80" placeholder="${t('chat.studentId')}"></label>
      <label><span class="smart-chat-field-label">${t('chat.details')}</span><textarea id="inquiryDraftBody" name="body" maxlength="4000" rows="5" required placeholder="${t('chat.describeIssue')}"></textarea></label>
      <div class="smart-chat-inquiry-form-actions"><button type="button" class="btn-secondary" data-close-ticket-modal>${t('chat.cancel')}</button><button id="inquiryDraftSubmitBtn" type="submit" class="btn-primary">${t('chat.createTicket')}</button></div>
    </form>
  </section>`;
  document.body.appendChild(overlay);
  const close=()=>_closeInquiryDraft();
  overlay.querySelectorAll('[data-close-ticket-modal]').forEach(button=>button.addEventListener('click',close));
  overlay.addEventListener('click',event=>{if(event.target===overlay)close();});
  overlay.querySelector('#inquiryDraftForm')?.addEventListener('submit',_submitInquiryDraft);
  overlay.querySelector('#inquiryDraftSubject')?.focus();
}
async function _newInquiryTicket(){_inquiryDraft=true;_renderInquiryDraft();}
async function _submitInquiryDraft(e){
  e?.preventDefault?.();
  const subject=document.getElementById('inquiryDraftSubject')?.value.trim();
  const body=document.getElementById('inquiryDraftBody')?.value.trim();
  const priority=document.getElementById('inquiryDraftPriority')?.value||'NORMAL';
  const studentId=document.getElementById('inquiryDraftStudent')?.value.trim()||null;
  const btn=document.getElementById('inquiryDraftSubmitBtn');
  if(!subject||!body)return false;
  if(btn){btn.disabled=true;btn.textContent=t('chat.loading');}
  try{
    const r=await API.createInquiryTicket(subject,body,studentId,priority);
    if(!r?.ok||!r.ticket?.id)throw new Error(r?.error||'ticket_create_failed');
    _inquiryTicketId=Number(r.ticket.id);
    _inquiryDraft=null;
    document.getElementById('inquiryDraftOverlay')?.remove();
    await _loadInquiryTickets();
  }catch(e){
    showToast(t('chat.ticketCreateFailed'));
    const current=document.getElementById('inquiryDraftSubmitBtn');
    if(current){current.disabled=false;current.textContent=t('chat.createTicket');}
  }
  return false;
}
let _announcementComposerOpen=false;
let _announcementComposerScrollY=0;
let _announcementComposerBodyStyles=null;
let _announcementComposerPlaceholder=null;
function _mountAnnouncementComposerOverlay(card){
  if(!card || card.parentElement===document.body)return;
  // A transformed/scrolling chat ancestor can become the containing block for
  // position:fixed. Portal the overlay to body so it owns the real viewport.
  _announcementComposerPlaceholder=document.createComment('announcement-composer-position');
  card.parentNode.insertBefore(_announcementComposerPlaceholder,card);
  document.body.appendChild(card);
}
function _restoreAnnouncementComposerOverlay(card){
  if(!card || card.parentElement!==document.body)return;
  // Reparenting a fixed overlay can trigger scroll anchoring in mobile browsers.
  // Preserve every chat stream's position across the move, not just window.scrollY.
  const streamPositions=Array.from(document.querySelectorAll('.chat-stream')).map(el=>[el,el.scrollTop]);
  if(_announcementComposerPlaceholder?.isConnected){
    _announcementComposerPlaceholder.parentNode.insertBefore(card,_announcementComposerPlaceholder);
    _announcementComposerPlaceholder.remove();
  }else{
    // The chat workspace was re-rendered while the overlay was open.
    card.remove();
  }
  _announcementComposerPlaceholder=null;
  const restoreStreamPositions=()=>streamPositions.forEach(([el,top])=>{
    if(el.isConnected)el.scrollTop=top;
  });
  restoreStreamPositions();
  // Apply once after layout/scroll anchoring has settled as well.
  requestAnimationFrame(restoreStreamPositions);
}
function _lockAnnouncementPageScroll(){
  // The composer is a fixed viewport overlay. Do not change body positioning,
  // overflow, or window scroll here: mobile browsers can shift the chat workspace
  // when those properties change. The overlay/root state handles interaction.
  _announcementComposerScrollY=Number.isFinite(window.scrollY)?window.scrollY:0;
}
function _unlockAnnouncementPageScroll(){
  // Intentionally preserve the current page scroll position when dismissing.
  _announcementComposerBodyStyles=null;
}
window._toggleAnnouncementComposer=function(force=null){
  if(!window.APP?.is_admin)return;
  const nextOpen=force===null?!_announcementComposerOpen:!!force;
  if(!_announcementComposerOpen&&nextOpen)_lockAnnouncementPageScroll();
  if(_announcementComposerOpen&&!nextOpen)_unlockAnnouncementPageScroll();
  _announcementComposerOpen=nextOpen;
  const card=document.getElementById('announcementComposer');
  const buttons=[document.getElementById('announcementComposerToggle'),document.getElementById('announcementComposerToggleMobile')].filter(Boolean);
  if(card){
    if(_announcementComposerOpen)_mountAnnouncementComposerOverlay(card);
    card.classList.toggle('is-open',_announcementComposerOpen);
    card.onclick=event=>{if(event.target===card)window._toggleAnnouncementComposer(false);};
    if(!_announcementComposerOpen)_restoreAnnouncementComposerOverlay(card);
  }
  document.documentElement.classList.toggle('scms-announcement-composer-open',_announcementComposerOpen);
  buttons.forEach(btn=>{
    btn.setAttribute('aria-expanded',String(_announcementComposerOpen));
    btn.textContent=_announcementComposerOpen?'×':'+';
    btn.title=_announcementComposerOpen?t('chat.closeOfficialMessage'):t('chat.newOfficialMessage');
    btn.setAttribute('aria-label',_announcementComposerOpen?t('chat.closeOfficialMessage'):t('chat.newOfficialMessage'));
  });
  // Do not move focus automatically on mobile: focusing a control inside a
  // fixed overlay can scroll the underlying document in mobile browser engines.
  // The close button remains reachable through normal keyboard navigation.
};
if(!window.__SCMS_ANNOUNCEMENT_COMPOSER_ESCAPE_BOUND__){
  window.__SCMS_ANNOUNCEMENT_COMPOSER_ESCAPE_BOUND__=true;
  document.addEventListener('keydown',event=>{
    if(event.key==='Escape'&&_announcementComposerOpen)window._toggleAnnouncementComposer(false);
  });
}
function _announcementExcerpt(value,limit=96){
  const text=String(value||'').replace(/\s+/g,' ').trim();
  if(!text)return '';
  return text.length>limit?text.slice(0,limit-1).trimEnd()+'…':text;
}
function _formatAnnouncementDate(value){
  if(!value)return '';
  const date=new Date(value);
  return Number.isNaN(date.getTime())?String(value):date.toLocaleString([], {dateStyle:'medium',timeStyle:'short'});
}
function _renderAnnouncementList(rows){
  const list=document.getElementById('announcementList');
  if(!list)return;
  list.innerHTML=rows.map(a=>{
    // Announcement IDs are UUIDs from Postgres; never coerce them to Number.
    const id=String(a.id||'');
    if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id))return '';
    const type=String(a.message_type||t('chat.officialNotices'));
    const excerpt=_announcementExcerpt(a.body);
    const date=_formatAnnouncementDate(a.created_at);
    const unread=!a.read_at;
    const summary=excerpt||_announcementExcerpt(a.reason)||t('chat.officialNotices');
    const accessible=[t('chat.officialAnnouncements'),type,summary,date].filter(Boolean).join(', ');
    const selected=id===String(_announcementId||'');
    return '<button type="button" class="smart-chat-channel-card smart-chat-announcement-card '+(selected?'active':'')+'" aria-label="'+esc(accessible)+'" aria-current="'+(selected?'true':'false')+'" onclick="_openAnnouncement(\''+id+'\')">'+
      '<span class="smart-chat-channel-icon" aria-hidden="true">📢</span>'+
      '<span class="smart-chat-channel-copy"><strong>'+esc(type)+'</strong>'+
      '<small class="smart-chat-announcement-excerpt">'+esc(summary)+'</small>'+
      '<small class="smart-chat-announcement-date">'+esc(date)+'</small></span>'+
      (unread?'<span class="smart-chat-announcement-unread" aria-hidden="true">•</span>':'<span class="smart-chat-channel-chevron" aria-hidden="true">›</span>')+
      '</button>';
  }).join('');
}
function _renderAnnouncementWorkspace(){
  const composer=window.APP?.is_admin ? `<div id="announcementComposer" class="smart-chat-composer-drawer${_announcementComposerOpen?' is-open':''}">${_renderAdminComposer()}</div>` : '';
  return _chatChannelBack(t('chat.officialAnnouncements')) + composer +
    '<div class="smart-chat-direct-shell smart-chat-announcement-shell'+(_announcementId?' has-selection':'')+'">'+
    `<aside class="smart-chat-direct-list"><div class="smart-chat-direct-list-head"><div><div class="smart-chat-kicker">${t('chat.officialAnnouncements')}</div><strong>${t('chat.officialAnnouncements')}</strong></div><div class="smart-chat-list-actions">`+
    (window.APP?.is_admin ? `<button type="button" class="smart-chat-add-btn" id="announcementComposerToggle" onclick="_toggleAnnouncementComposer()" aria-expanded="${_announcementComposerOpen?'true':'false'}" aria-controls="announcementComposer" title="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}">${_announcementComposerOpen?'×':'+'}</button>` : '')+
    `<button type="button" class="smart-chat-refresh-btn" onclick="_loadAnnouncementWorkspace()" aria-label="${t('chat.refresh')}" title="${t('chat.refresh')}">↻</button></div></div>`+
    '<div id="announcementList" class="smart-chat-conversation-list" aria-label="'+esc(t('chat.officialAnnouncements'))+'"></div></aside>'+
    `<section class="smart-chat-direct-conversation"><div id="announcementHead" class="smart-chat-conversation-head"><div><strong>${t('chat.officialAnnouncements')}</strong><small>${t('chat.officialNotices')}</small></div>${window.APP?.is_admin ? `<button type="button" class="smart-chat-announcement-add-mobile" id="announcementComposerToggleMobile" onclick="_toggleAnnouncementComposer()" aria-expanded="${_announcementComposerOpen?'true':'false'}" aria-controls="announcementComposer" aria-label="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}" title="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}">${_announcementComposerOpen?'×':'+'}</button>` : ''}<span class="smart-chat-verified-pill">${t('chat.verifiedStaffOnly')}</span></div><div id="announcementStream" class="chat-stream" aria-live="polite"><div class="chat-empty"><div class="chat-empty-icon">📢</div><div class="chat-empty-title">${t('chat.officialAnnouncements')}</div><div class="chat-empty-sub">${t('chat.emptySub')}</div></div></div></section></div>`;
}
async function _loadAnnouncementWorkspace(autoOpen=true){
  const cached=Array.isArray(window._chatAnnouncements)?window._chatAnnouncements:null;
  const cachedList=document.getElementById('announcementList');
  if(cachedList&&cached?.length){
    _renderAnnouncementList(cached);
    const selected=cached.find(item=>String(item.id)===String(_announcementId))||(autoOpen?cached[0]:null);
    if(selected)window._openAnnouncement(String(selected.id));
  }
  try{
    const rows=await API.getStaffAnnouncements(50);
    const list=document.getElementById('announcementList'),stream=document.getElementById('announcementStream');
    if(!list||!stream)return;
    window._chatAnnouncements=rows;
    if(!rows.length){_announcementId=null;list.innerHTML=`<div class="smart-chat-list-empty-card"><div class="icon">📢</div><strong>${t('chat.emptyTitle')}</strong><small>${t('chat.emptySub')}</small></div>`;stream.innerHTML=`<div class="chat-empty"><div class="chat-empty-icon">📢</div><div class="chat-empty-title">${t('chat.emptyTitle')}</div><div class="chat-empty-sub">${t('chat.emptySub')}</div></div>`;return;}
    _renderAnnouncementList(rows);
    if(autoOpen && !_announcementId) await _openAnnouncement(String(rows[0].id));
   }catch(e){const list=document.getElementById('announcementList');const cachedRows=Array.isArray(window._chatAnnouncements)?window._chatAnnouncements:[];if(list&&cachedRows.length)_renderAnnouncementList(cachedRows);else if(list)list.innerHTML=`<div class="chat-error"><div>📢</div><div>${t('chat.loadFailed')}</div><button type="button" class="btn-secondary" onclick="_loadAnnouncementWorkspace(false)">${t('chat.retry')}</button></div>`;}
}
window._openAnnouncement=async function(id){
  const a=(window._chatAnnouncements||[]).find(x=>String(x.id)===String(id));
  const stream=document.getElementById('announcementStream');if(!a||!stream)return;
  const requestToken=++_announcementOpenRequest;
  _announcementId=String(id);
  const shell=document.querySelector('.smart-chat-announcement-shell');if(shell)shell.classList.add('has-selection');
  _renderAnnouncementList(window._chatAnnouncements||[]);
  const head=document.getElementById('announcementHead');
  if(head)head.innerHTML=`<div class="smart-chat-direct-peer"><button type="button" class="smart-chat-mobile-back" onclick="_clearAnnouncementSelection()" aria-label="${t('chat.officialAnnouncements')}">‹</button><div><strong>${esc(a.message_type||t('chat.officialAnnouncements'))}</strong><small>${esc(_formatAnnouncementDate(a.created_at))}</small></div></div>${window.APP?.is_admin ? `<button type="button" class="smart-chat-announcement-add-mobile" id="announcementComposerToggleMobile" onclick="_toggleAnnouncementComposer()" aria-expanded="${_announcementComposerOpen?'true':'false'}" aria-controls="announcementComposer" aria-label="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}" title="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}">${_announcementComposerOpen?'×':'+'}</button>` : ''}<span class="smart-chat-verified-pill">${t('chat.verifiedStaffOnly')}</span>`;
  stream.innerHTML=`<article class="smart-chat-official-preview smart-chat-announcement-detail"><div class="smart-chat-preview-label">${t('chat.officialNotices')}</div><h2 class="smart-chat-preview-header">${esc(a.message_type||t('chat.officialAnnouncements'))}</h2><div class="smart-chat-preview-meta">${esc(_formatAnnouncementDate(a.created_at))}</div><div class="smart-chat-preview-reason"><span>${esc(a.reason||t('chat.officialNotices'))}</span></div><div class="smart-chat-preview-body">${esc(a.body||'').replace(/\n/g,'<br>')}</div></article>`;
  try{
    if(API.markStaffAnnouncementRead){
      const result=await API.markStaffAnnouncementRead(id);
      if(result?.ok!==true)throw new Error(result?.error||'announcement_read_failed');
      a.read_at=a.read_at||new Date().toISOString();
      // The server may finish an older read receipt after another announcement
      // is selected. Update the detail pane only if this request still owns it.
      if(requestToken===_announcementOpenRequest&&String(_announcementId)===String(id)&&document.getElementById('announcementStream')===stream){
        const meta=stream.querySelector('.smart-chat-preview-meta');
        if(meta)meta.textContent=_formatAnnouncementDate(a.created_at);
      }
      _renderAnnouncementList(window._chatAnnouncements||[]);
      window._invalidateChatUnreadRefresh?.();
    }
  }catch(e){
    // Keep the item unread unless the server confirms the read receipt.
  }
};
window._clearAnnouncementSelection=function(){
  _announcementOpenRequest++;
  _announcementId=null;
  const shell=document.querySelector('.smart-chat-announcement-shell');if(shell)shell.classList.remove('has-selection');
  const head=document.getElementById('announcementHead');
  if(head)head.innerHTML=`<div><strong>${t('chat.officialAnnouncements')}</strong><small>${t('chat.officialNotices')}</small></div>${window.APP?.is_admin ? `<button type="button" class="smart-chat-announcement-add-mobile" id="announcementComposerToggleMobile" onclick="_toggleAnnouncementComposer()" aria-expanded="${_announcementComposerOpen?'true':'false'}" aria-controls="announcementComposer" aria-label="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}" title="${t(_announcementComposerOpen?'chat.closeOfficialMessage':'chat.newOfficialMessage')}">${_announcementComposerOpen?'×':'+'}</button>` : ''}<span class="smart-chat-verified-pill">${t('chat.verifiedStaffOnly')}</span>`;
  const stream=document.getElementById('announcementStream');
  if(stream)stream.innerHTML=`<div class="chat-empty"><div class="chat-empty-icon">📢</div><div class="chat-empty-title">${t('chat.emptyTitle')}</div><div class="chat-empty-sub">${t('chat.emptySub')}</div></div>`;
  _renderAnnouncementList(window._chatAnnouncements||[]);
};
function _renderDirectWorkspace() {
  return _chatChannelBack(t('chat.schoolChat')) + `
    <div class="smart-chat-direct-shell${_directConversationId ? ' has-selection' : ''}">
      <aside class="smart-chat-direct-list">
        <div class="smart-chat-direct-list-head"><div><div class="smart-chat-kicker">${t('chat.privateLabel')}</div><strong>${t('chat.directMessages')}</strong></div><button type="button" onclick="_loadDirectWorkspace()" title="${t('chat.refresh')}">↻</button></div>
        <label class="smart-chat-direct-search"><span>⌕</span><input id="directStaffSearch" placeholder="${t('chat.findTeacher')}" oninput="_renderDirectDirectory()"></label>
        <div id="directConversationList" class="smart-chat-conversation-list smart-chat-direct-people" aria-label="${esc(t('chat.directMessages'))}"></div>
      </aside>
      <section class="smart-chat-direct-conversation">
        <div id="directConversationHead" class="smart-chat-conversation-head"><div><strong>${t('chat.selectTeacher')}</strong><small>${t('chat.activeStaffOnly')}</small></div><span class="smart-chat-verified-pill">${t('chat.verifiedStaffOnly')}</span></div>
        <div id="directMessageStream" class="chat-stream smart-chat-direct-stream"><div class="chat-empty"><div class="chat-empty-icon">👤</div><div class="chat-empty-title">${t('chat.chooseTeacher')}</div><div class="chat-empty-sub">${t('chat.startPrivateConversation')}</div></div></div>
        <form class="chat-composer smart-chat-direct-composer" onsubmit="return sendDirectChat(event)">
          <textarea id="directChatInput" placeholder="${t('chat.startDirect')}" rows="1" disabled oninput="_autoGrowChatInput(this)" onkeydown="_directKeydown(event)"></textarea>
          <button type="submit" class="chat-send-btn" id="directChatSendBtn" disabled><svg viewBox="0 0 24 24" aria-hidden="true"><line x1="22" y1="2" x2="11" y2="13"/><polygon points="22 2 15 22 11 13 2 9 22 2"/></svg></button>
        </form>
      </section>
    </div>`;
}

async function _loadDirectWorkspace() {
  // Paint last successful rows immediately; refresh in the background.
  if (_directStaff.length) _renderDirectDirectory();
  if (_directConversations.length) _renderDirectConversationList();
  try {
    const [staff, conversations] = await Promise.all([API.getDirectStaffDirectory(), API.getDirectConversations()]);
    _directStaff = Array.isArray(staff) ? staff : [];
    _directConversations = Array.isArray(conversations) ? conversations : [];
    _renderDirectDirectory(); _renderDirectConversationList();
    if (_directConversationId) {
      const current = _directConversations.find(c => Number(c.conversation_id) === Number(_directConversationId));
      if (current) _directPeer = current;
      await _loadDirectMessages();
    }
  } catch (e) {
    // A transient network/RPC failure is not an empty directory. Preserve the last
    // successful rows and only show a blocking error when nothing has loaded yet.
    if (!_directStaff.length) _renderDirectDirectory();
    if (!_directConversations.length) _renderDirectConversationList();
    const stream=document.getElementById('directMessageStream');
    if(stream && !_directConversationId && !_directStaff.length && !_directConversations.length)
      stream.innerHTML=`<div class="chat-error"><div>💬</div><div>${t('chat.unableLoadDirect')}</div><button class="btn-secondary" onclick="_loadDirectWorkspace()">${t('chat.retry')}</button></div>`;
  }
}

function _directAvatarMarkup(person, large = false) {
  const name = String(person?.teacher_name || '?').trim();
  const initial = esc(Array.from(name)[0] || '?');
  const rawPhoto = String(person?.photo_url || '').trim();
  // Only render HTTPS or same-origin absolute paths from the existing profile record.
  const safePhoto = (/^https:\/\/[^\s"'<>]+$/i.test(rawPhoto) ||
    (/^\/(?!\/)[^"'<>]*$/.test(rawPhoto))) ? rawPhoto : '';
  const image = safePhoto
    ? `<img class="smart-chat-profile-photo" src="${esc(safePhoto)}" alt="" loading="lazy" decoding="async" referrerpolicy="no-referrer" onerror="this.remove()">`
    : '';
  return `<span class="smart-chat-direct-avatar${large ? ' large' : ''}" aria-hidden="true">${image}<span class="smart-chat-avatar-initial">${initial}</span></span>`;
}

function _renderDirectConversationList() {
  const root=document.getElementById('directConversationList');
  if(!root)return;
  const q=String(document.getElementById('directStaffSearch')?.value||'').trim().toLowerCase();
  const matches=person=>!q||String(person.teacher_name||'').toLowerCase().includes(q)||String(person.role||'').toLowerCase().includes(q);
  const conversations=_directConversations.filter(matches);
  const existingIds=new Set(_directConversations.map(c=>String(c.teacher_id)));
  const available=_directStaff.filter(person=>!existingIds.has(String(person.teacher_id))&&matches(person));
  const conversationRows=conversations.map(c=>`<button type="button" class="smart-chat-direct-person smart-chat-direct-item smart-chat-directory-item ${Number(c.conversation_id)===Number(_directConversationId)?'active':''}" onclick="openDirectChat('${esc(c.teacher_id)}')">${_directAvatarMarkup(c)}<span><strong>${esc(c.teacher_name)}</strong><small>${esc(c.last_message||t('chat.noMessages'))}</small></span>${Number(c.unread_count)>0?`<b class="smart-chat-unread">${esc(c.unread_count)}</b>`:'<b class="smart-chat-direct-open" aria-hidden="true">›</b>'}</button>`).join('');
  const availableRows=available.map(person=>`<button type="button" class="smart-chat-direct-person smart-chat-directory-item" onclick="openDirectChat('${esc(person.teacher_id)}')">${_directAvatarMarkup(person)}<span><strong>${esc(person.teacher_name)}</strong><small>${esc(person.role||t('chat.teacher'))}</small></span><b class="smart-chat-direct-open" aria-hidden="true">＋</b></button>`).join('');
  root.innerHTML=conversationRows+availableRows||`<div class="smart-chat-list-empty">${q?t('chat.noActiveTeacher'):t('chat.noConversations')}</div>`;
}

function _renderDirectDirectory() { _renderDirectConversationList(); }

window.openDirectChat=async function(teacherId){
  try{
    const result=await API.openDirectConversation(teacherId);
    if(!result?.ok)throw new Error(result?.error||t('chat.unableOpenConversation'));
    _directConversationId=Number(result.conversation_id);
    _directPeer=result.peer||_directStaff.find(t=>t.teacher_id===teacherId)||null;
    _setDirectMobileView(true);
    _renderDirectConversationList();_renderDirectHeader();_setDirectComposer(true);
    await _loadDirectMessages();
  }catch(e){showToast(t('chat.unableOpenConversation'));}
};

function _renderDirectHeader(){
  const root=document.getElementById('directConversationHead');
  if(!root||!_directPeer)return;
  root.innerHTML=`
    <div class="smart-chat-direct-peer"><button type="button" class="smart-chat-mobile-back" onclick="_clearDirectSelection()" aria-label="${t('chat.directMessages')}" title="${t('chat.directMessages')}"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="m15 18-6-6 6-6"/></svg></button>${_directAvatarMarkup(_directPeer,true)}<div><strong>${esc(_directPeer.teacher_name)}</strong><small>${esc(_directPeer.role||t('chat.teacher'))}</small></div></div>`;
}

function _setDirectMobileView(selected) {
  const shell = document.querySelector('.smart-chat-direct-shell');
  if (shell) shell.classList.toggle('has-selection', !!selected);
}

function _setDirectComposer(enabled){
  const input=document.getElementById('directChatInput'),btn=document.getElementById('directChatSendBtn');
  if(input){input.disabled=!enabled;input.placeholder=enabled?t('chat.writePrivate'):t('chat.startDirect');}
  if(btn)btn.disabled=!enabled;
}

window._clearDirectSelection=function(){_directConversationId=null;_directPeer=null;_setDirectMobileView(false);_renderChatMode();};

async function _loadDirectMessages(silent=false){
  if(!_directConversationId)return;
  const conversationId=_directConversationId;
  try{
    const rows=await API.getDirectMessages(conversationId,50);
    if(conversationId!==_directConversationId)return;
    const stream=document.getElementById('directMessageStream');
    if(!stream)return;
    const signature=String(conversationId)+':'+JSON.stringify((Array.isArray(rows)?rows:[]).map(m=>[m.id,m.sender_teacher_id,m.text,m.created_at]));
    if(stream.dataset.messageSignature!==signature){
      if(!rows.length)stream.innerHTML=`<div class="chat-empty"><div class="chat-empty-icon">💬</div><div class="chat-empty-title">${t('chat.newConversation')}</div><div class="chat-empty-sub">${t('chat.sendFirstPrivate')}</div></div>`;
      else _renderDirectMessages(rows);
      stream.dataset.messageSignature=signature;
    }
    _renderDirectHeader();_setDirectComposer(true);
    if(!silent&&typeof API.markDirectRead==='function'){
      try{
        const readResult=await API.markDirectRead(conversationId);
        if(conversationId!==_directConversationId)return;
        // Only clear the badge after the backend confirms the read receipt.
        if(readResult?.ok===true){
          const conversation=_directConversations.find(c=>Number(c.conversation_id)===conversationId);
          if(conversation)conversation.unread_count=0;
          _renderDirectConversationList();
          window._invalidateChatUnreadRefresh?.();
        }
      }catch(_){ /* preserve unread state when the read receipt fails */ }
    }
  }catch(e){
    // Keep the last successful conversation visible during a transient failure.
    const stream=document.getElementById('directMessageStream');
    if(stream&&!stream.dataset.messageSignature)stream.innerHTML=`<div class="chat-error"><div>💬</div><div>${t('chat.unableLoadConversation')}</div><button class="btn-secondary" onclick="_loadDirectMessages()">${t('chat.retry')}</button></div>`;
  }
}

function _renderDirectMessages(messages){
  const stream=document.getElementById('directMessageStream');
  if(!stream)return;
  const grouped={};
  messages.forEach(m=>{const day=(m.created_at||'').slice(0,10)||'unknown';(grouped[day]??=[]).push(m);});
  const myId=window.APP?.teacher_id;
  stream.innerHTML=Object.keys(grouped).sort().map(day=>`
    <div class="chat-day-sep"><span>${esc(_humanDay(day))}</span></div>
    ${grouped[day].map(m=>{
      const mine=m.sender_teacher_id===myId;
      const time=m.created_at?new Date(m.created_at).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}):'';
      return `<div class="chat-bubble-row ${mine?'mine':'theirs'}"><div class="chat-bubble"><div class="chat-bubble-text">${esc(m.text||'')}</div><div class="chat-bubble-time">${esc(time)}</div></div></div>`;
    }).join('')}`).join('');
  if(!_chatScrollLock)requestAnimationFrame(()=>{stream.scrollTop=stream.scrollHeight;});
}

window.sendDirectChat=async function(ev){
  ev?.preventDefault?.();
  const input=document.getElementById('directChatInput'),btn=document.getElementById('directChatSendBtn'),value=input?.value.trim();
  if(!_directConversationId||!value||!btn)return false;
  btn.disabled=true;input.disabled=true;
  try{
    const result=await API.sendDirectMessage(_directConversationId,value);
    if(!result?.ok)throw new Error(result?.error||t('chat.sendFailed'));
    input.value='';input.style.height='auto';await _loadDirectWorkspace();await _loadDirectMessages();
  }catch(e){showToast(t('chat.sendFailed'));}
  finally{btn.disabled=false;input.disabled=false;input.focus();}
  return false;
};

window._directKeydown=function(ev){if(ev.key==='Enter'&&!ev.shiftKey){ev.preventDefault();sendDirectChat(ev);}};

window._showSchoolChatChannels = function() { _chatChannel='staff'; _renderChatMode(); };

function _chatChannelBack() {
  // Channel switching is handled by the persistent tab rail; a second Back
  // control duplicates navigation and can mislead users about their active tab.
  return '';
}

window.switchChatChannel = function(channel) {
  const allowed = _chatQuickNavChannels().some(item => item.id === channel);
  if (!allowed) return;
  // A fixed composer can outlive its workspace when the root is re-rendered.
  // Dismiss it before leaving Announcements so the modal state and page scroll
  // lock cannot leak into another channel or reopen unexpectedly on return.
  if (_announcementComposerOpen && channel !== 'announcements') window._toggleAnnouncementComposer(false);
  _chatChannel = channel;
  if (_chatMode !== 'school') _chatMode = 'school';
  _renderChatQuickNav();
  _renderChatMode();
  _refreshChatChannelUnreadCounts();
  requestAnimationFrame(() => {
    const active = document.querySelector('#smartChatQuickNav .smart-chat-quick-channel.active');
    if (active) active.scrollIntoView({block:'nearest',inline:'center',behavior:'auto'});
  });
};

async function _loadChatMessages() {
  if (_chatMode !== 'school' || _chatChannel !== 'staff') return;
  try {
    const messages = await API.getChatMessages(_chatChannel, 50);
    window.APP.chatMessages = Array.isArray(messages) ? messages : [];
    _renderChatStream(window.APP.chatMessages);
  } catch (e) {
    // Do not replace valid messages with a transient RPC error/empty response.
    const stream = document.getElementById('chatStream');
    if (stream && (!Array.isArray(window.APP?.chatMessages) || window.APP.chatMessages.length === 0))
      stream.innerHTML = `<div class="chat-error"><div>💬</div><div>${t('chat.loadFailed')}</div><button class="btn-secondary" onclick="_loadChatMessages()">${t('chat.retry')}</button></div>`;
  }
}

function _renderChatStream(messages) {
  const stream = document.getElementById('chatStream');
  if (!stream) return;
  const signature = JSON.stringify((Array.isArray(messages) ? messages : []).map(m => [m.id,m.teacher_id,m.text,m.created_at,m.pending,m.failed]));
  if (stream.dataset.messageSignature === signature) return;
  stream.dataset.messageSignature = signature;
  if (!messages.length) {
    stream.innerHTML = `<div class="chat-empty"><div class="chat-empty-icon">💬</div><div class="chat-empty-title">${t('chat.emptyTitle')}</div><div class="chat-empty-sub">${t('chat.emptySub')}</div></div>`;
    return;
  }
  const grouped = {};
  messages.forEach(m => {
    const day = (m.created_at || m.sent_at || '').slice(0,10) || 'unknown';
    (grouped[day] = grouped[day] || []).push(m);
  });
  const myId = window.APP.teacher_id;
  stream.innerHTML = Object.keys(grouped).sort().map(day => `
    <div class="chat-day-sep"><span>${esc(_humanDay(day))}</span></div>
    ${grouped[day].map(m => {
      const mine = m.teacher_id === myId;
      const when = m.created_at || m.sent_at;
      const time = when ? new Date(when).toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'}) : '';
      const author = m.teacher_name || t('chat.unknownStaff');
      return `<div class="chat-bubble-row ${mine?'mine':'theirs'}${m.failed?' failed':''}${m.pending?' pending':''}">
        ${mine?'':`<div class="chat-bubble-avatar">${esc((author||'?')[0])}</div>`}
        <div class="chat-bubble">
          ${mine?'':`<div class="chat-bubble-author">${esc(author)}</div>`}
          <div class="chat-bubble-text">${esc(m.text||'')}</div>
          <div class="chat-bubble-time">${esc(time)}${m.pending?' · '+t('chat.pending'):''}${m.failed?' · '+t('chat.failed'):''}</div>
        </div>
      </div>`;
    }).join('')}`).join('');
  if (!_chatScrollLock) requestAnimationFrame(() => { stream.scrollTop = stream.scrollHeight; });
}

function _humanDay(iso) {
  if (!iso || iso === 'unknown') return '';
  const today = new Date().toISOString().slice(0,10);
  const yest = new Date(Date.now()-86400000).toISOString().slice(0,10);
  if (iso === today) return t('chat.today');
  if (iso === yest) return t('chat.yesterday');
  try { return new Date(iso).toLocaleDateString(I18N.dateLocale(),{weekday:'long',day:'numeric',month:'short'}); }
  catch { return iso; }
}

window.sendChat = async function(ev) {
  ev?.preventDefault?.();
  const input=document.getElementById('chatInput'), btn=document.getElementById('chatSendBtn');
  const text=input?.value.trim();
  if (_chatChannel !== 'staff') {
    showToast(t('chat.channelPreviewOnly'));
    return false;
  }
  if (!text || !btn) return false;
  btn.disabled=true; input.disabled=true;
  const optimistic={text,teacher_id:window.APP.teacher_id,teacher_name:window.APP.teacher_name,channel:_chatChannel,school_id:window.APP.school_id,created_at:new Date().toISOString(),pending:true};
  window.APP.chatMessages=Array.isArray(window.APP.chatMessages)?window.APP.chatMessages:[];
  window.APP.chatMessages.push(optimistic); _renderChatStream(window.APP.chatMessages);
  input.value=''; input.style.height='auto';
  try {
    const result=await API.sendChatMessage(_chatChannel,text);
    if(result&&(result.ok===true||result.success===true)){
      delete optimistic.pending;
      if(result.message){const idx=window.APP.chatMessages.indexOf(optimistic);if(idx>=0)window.APP.chatMessages[idx]=result.message;}
      _renderChatStream(window.APP.chatMessages); setTimeout(_loadChatMessages,1200);
    } else throw new Error((result&&(result.error||result.message))||t('chat.sendFailed'));
  } catch(e) {
    // Preserve the user's message in the composer so a transient send failure is recoverable.
    input.value=text; input.style.height='auto'; _autoGrowChatInput(input);
    optimistic.failed=true; delete optimistic.pending; _renderChatStream(window.APP.chatMessages); showToast(t('chat.sendFailed'));
  } finally { btn.disabled=false; input.disabled=false; input.focus(); }
  return false;
};

function escapeAiHtml(value) {
  return String(value).replace(/[&<>"]/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[ch]));
}
function _renderAiMarkdown(source) {
  const inline = value => escapeAiHtml(value)
    .replace(/\x60([^\x60]+)\x60/g,'<code>$1</code>')
    .replace(/\*\*(.+?)\*\*/g,'<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*\n]+)\*(?!\*)/g,'$1<em>$2</em>');
  const lines=String(source||'').replace(/\r/g,'').split('\n');
  const out=[];let listType='',items=[],table=[];
  const flushList=()=>{if(items.length){out.push('<'+listType+'>'+items.map(x=>'<li>'+inline(x)+'</li>').join('')+'</'+listType+'>');items=[];listType='';}};
  const flushTable=()=>{
    if(!table.length)return;
    const rows=table.map(row=>row.split('|').slice(1,-1).map(cell=>cell.trim())).filter(row=>!row.every(cell=>/^:?-{3,}:?$/.test(cell)));
    if(rows.length){const head=rows.shift();out.push('<div class="smart-chat-ai-table-wrap"><table class="smart-chat-ai-table"><thead><tr>'+head.map(cell=>'<th>'+inline(cell)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(row=>'<tr>'+row.map(cell=>'<td>'+inline(cell)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>');}
    table=[];
  };
  for(const raw of lines){
    const line=raw.trim();
    if(line.startsWith('|')&&line.endsWith('|')){flushList();table.push(line);continue;}
    flushTable();
    if(!line){flushList();continue;}
    const bullet=line.match(/^[-*]\s+(.+)$/),numbered=line.match(/^\d+[.)]\s+(.+)$/);
    if(bullet||numbered){const type=bullet?'ul':'ol';if(listType&&listType!==type)flushList();listType=type;items.push((bullet||numbered)[1]);continue;}
    flushList();
    const heading=line.match(/^(#{1,3})\s+(.+)$/);
    if(heading){const level=heading[1].length;out.push('<h'+level+'>'+inline(heading[2])+'</h'+level+'>');continue;}
    if(/^>\s?/.test(line)){out.push('<blockquote>'+inline(line.replace(/^>\s?/,''))+'</blockquote>');continue;}
    out.push('<p>'+inline(line)+'</p>');
  }
  flushList();flushTable();return out.join('');
}
window._runAiQuickAction = function(id) {
  const prompts={today:'Today schedule',task:'Schedule a task',timetable:'Check timetable',tomorrow:'Plan tomorrow'};
  const prompt=prompts[id];
  if(!prompt)return;
  _closeChatTypeMenu();
  _aiPrompt(prompt);
};

window._aiPrompt = async function(value) {
  const input=document.getElementById('aiChatInput');
  const button=input?.parentElement?.querySelector('button');
  const status=document.getElementById('aiChatStatus');
  const results=document.getElementById('aiChatResults');
  const message=String(value||'').trim();
  if(!message || window._aiPromptBusy) return;
  const endpoint=window.SCMS_CONFIG?.N8N_AI_WEBHOOK;
  const session=typeof getWebSession==='function' ? getWebSession() : null;
  const sessionToken=session?.session_token;
  if(!endpoint || !window.SCMS_CONFIG?.BACKEND_ENABLED) {
    if(status) status.textContent='AI connection is not enabled in this environment.';
    return;
  }
  if(!sessionToken) {
    if(status) status.textContent='Your SCMS web session is missing or expired. Sign in again.';
    return;
  }
  window._aiPromptBusy=true;
  if(input) { input.value=''; input.disabled=true; }
  if(button) button.disabled=true;
  if(status) status.textContent='Connecting to SCMS AI…';
  const addLine=(kind,text)=>{
    if(!results) return null;
    const line=document.createElement('div');
    line.className='smart-chat-ai-message '+kind;
    line.innerHTML=kind==='assistant'?_renderAiMarkdown(String(text||'')):escapeAiHtml(String(text||''));
    results.appendChild(line);
    results.scrollTop=results.scrollHeight;
    return line;
  };
  addLine('user',message);
  const typingLine=document.createElement('div');
  typingLine.className='smart-chat-ai-message assistant smart-chat-ai-typing';
  typingLine.setAttribute('role','status');
  typingLine.setAttribute('aria-label','AI is responding');
  typingLine.innerHTML='<span class="smart-chat-ai-typing-label">AI is thinking</span><span class="smart-chat-ai-dots" aria-hidden="true"><i></i><i></i><i></i></span>';
  if(results){results.appendChild(typingLine);results.scrollTop=results.scrollHeight;}
  const controller=new AbortController();
  const timer=setTimeout(()=>controller.abort(),20000);
  try {
    const response=await fetch(endpoint,{
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({message,session_token:sessionToken,channel:'staff'}),
      signal:controller.signal
    });
    let payload;
    try { payload=await response.json(); }
    catch (_) { throw new Error('AI service returned an invalid response.'); }
    if(!response.ok) {
      const reason=payload?.message||payload?.error||('HTTP '+response.status);
      throw new Error(reason);
    }
    const data=payload?.response||payload;
    if(data?.confirmation_required) {
      addLine('assistant',(data.summary||'This action needs confirmation.')+' Review the action, then confirm to execute it or cancel it.');
      if(status) status.textContent='Confirmation required. No business action has run yet.';
      const controls=document.createElement('div');
      controls.className='smart-chat-ai-confirm-controls';
      const confirmButton=document.createElement('button');
      confirmButton.type='button';
      confirmButton.className='smart-chat-ai-confirm';
      confirmButton.textContent='Confirm and execute';
      const cancelButton=document.createElement('button');
      cancelButton.type='button';
      cancelButton.className='smart-chat-ai-cancel';
      cancelButton.textContent='Cancel';
      const finishConfirmation=async(confirmed)=>{
        confirmButton.disabled=true;
        cancelButton.disabled=true;
        if(status) status.textContent=confirmed?'Verifying confirmation and executing through SCMS…':'Cancelling confirmation…';
        const confirmationController=new AbortController();
        const confirmationTimer=setTimeout(()=>confirmationController.abort(),20000);
        try {
          const confirmationResponse=await fetch(endpoint,{
            method:'POST',
            headers:{'Content-Type':'application/json'},
            body:JSON.stringify({
              message,
              session_token:sessionToken,
              channel:'staff',
              confirmed,
              confirmation_id:String(data.confirmation_id||''),
              action_digest:String(data.action_digest||''),
              cancel_confirmation:!confirmed
            }),
            signal:confirmationController.signal
          });
          let confirmationPayload;
          try { confirmationPayload=await confirmationResponse.json(); }
          catch (_) { throw new Error('SCMS returned an invalid confirmation response.'); }
          const confirmationData=confirmationPayload?.response||confirmationPayload;
          if(!confirmationResponse.ok || confirmationData?.ok===false) {
            throw new Error(confirmationData?.message||confirmationData?.error||('HTTP '+confirmationResponse.status));
          }
          controls.remove();
          addLine('assistant',confirmationData?.message||confirmationData?.reply||(
            confirmed?'SCMS accepted the confirmed action.':'Confirmation cancelled. No business action was executed.'
          ));
          if(status) status.textContent=confirmed?'SCMS action response received.':'Confirmation cancelled.';
        } catch(confirmationError) {
          const reason=confirmationError?.name==='AbortError'?'Confirmation request timed out. Please check the SCMS result before retrying.':(confirmationError?.message||'Confirmation request failed.');
          addLine('error',reason);
          if(status) status.textContent='Confirmation could not be verified. Do not retry until the result is checked.';
          confirmButton.disabled=false;
          cancelButton.disabled=false;
        } finally {
          clearTimeout(confirmationTimer);
        }
      };
      confirmButton.addEventListener('click',()=>finishConfirmation(true));
      cancelButton.addEventListener('click',()=>finishConfirmation(false));
      controls.append(confirmButton,cancelButton);
      if(results) results.appendChild(controls);
    } else {
      const answer=data?.reply||data?.message||data?.summary||
        (data?.ready===false?'Please provide more details.':
        (data?.ok===true?'Request processed.':'The AI service returned no answer.'));
      addLine('assistant',answer);
      if(status) status.textContent=data?.ok===false?'Request rejected by SCMS.':'Connected to SCMS AI.';
    }
  } catch(error) {
    const message=error?.name==='AbortError'?'SCMS AI request timed out. Please retry.':(error?.message||'SCMS AI request failed.');
    addLine('error',message);
    if(status) status.textContent='AI request failed. The existing school chat is unchanged.';
  } finally {
    typingLine?.remove();
    clearTimeout(timer);
    window._aiPromptBusy=false;
    if(input) { input.disabled=false; input.focus(); }
    if(button) button.disabled=false;
  }
};

window.startChatPolling=function(){
  if(_chatPollTimer)return;
  let unreadRefreshTick = 0;
  _chatPollTimer=setInterval(async ()=>{
    if(window.APP?.currentPage!=='chat')return;
    unreadRefreshTick = (unreadRefreshTick + 1) % 6;
    if(unreadRefreshTick === 0 && _chatMode === 'school') _refreshChatChannelUnreadCounts();
    if(_chatMode!=='school')return;
    if(_chatChannel==='staff'){
      _loadChatMessages();
    }else if(_chatChannel==='direct' && _directConversationId){
      if(_directPollBusy)return;
      _directPollBusy=true;
      try{ await _loadDirectMessages(true); }
      finally{ _directPollBusy=false; }
    }
    // Other workspaces own their refresh actions. Do not call the All Staff
    // message endpoint while a different channel is open.
  },5000);
};
window.stopChatPolling=function(){
  if(_chatPollTimer){clearInterval(_chatPollTimer);_chatPollTimer=null;}
  _directPollBusy=false;
};
window._autoGrowChatInput=function(el){el.style.height='auto';el.style.height=Math.min(el.scrollHeight,100)+'px';};
window._chatKeydown=function(ev){if(ev.key==='Enter'&&!ev.shiftKey){ev.preventDefault();sendChat(ev);}};

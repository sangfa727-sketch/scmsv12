'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const landing = fs.readFileSync('js/00_landing.js', 'utf8');
const index = fs.readFileSync('index.html', 'utf8');
const edge = fs.readFileSync('supabase/functions/teacher-auth/index.ts', 'utf8');

test('Teacher Login Name/PIN uses its dedicated rate-limited login-name gateway action', () => {
  const modalStart = landing.indexOf('window.openWebLoginModal = function');
  const modalEnd = landing.indexOf('\nwindow.closeWebLoginModal', modalStart);
  assert.ok(modalStart >= 0 && modalEnd > modalStart);
  const modal = landing.slice(modalStart, modalEnd);
  assert.match(modal, /login\.loginName/);
  assert.match(modal, /login\.pin/);
  assert.doesNotMatch(modal, />Email<|Email address/);

  const loginStart = landing.indexOf('window.doWebLogin = async function');
  const loginEnd = landing.indexOf('\nwindow.getWebSession', loginStart);
  assert.ok(loginStart >= 0 && loginEnd > loginStart);
  const login = landing.slice(loginStart, loginEnd);
  assert.match(login, /callTeacherAuthGateway\('teacher_login'/);
  assert.match(edge, /rpcName = "rpc_teacher_login_by_login_name"/);
  assert.match(login, /p_login_name:\s*identity/);
  assert.doesNotMatch(login, /rpc_teacher_login['"`]/);
  assert.doesNotMatch(login, /p_email:\s*identity/);
});

test('Teacher login script cache key is refreshed for deployed clients', () => {
  assert.match(index, /js\/00_landing\.js\?v=20261209a/);
});

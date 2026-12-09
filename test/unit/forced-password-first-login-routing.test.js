'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '../..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

test('Google first-login flow opens mandatory password modal before app boot', () => {
  const source = read('js/19_google_auth.js');
  const start = source.indexOf('function _completeLogin(');
  const end = source.indexOf('\nfunction _setGoogleStatus', start);
  assert.notEqual(start, -1, '_completeLogin must exist');
  assert.notEqual(end, -1, '_completeLogin block must be bounded');
  const body = source.slice(start, end);
  const gate = body.indexOf('if (webSession.must_change_password)');
  const modal = body.indexOf("window.openChangePasswordModal({ first_time: true })");
  const boot = body.indexOf("window.bootAfterLogin()");
  assert.ok(gate >= 0, 'Google login must check must_change_password');
  assert.ok(modal > gate, 'Google login must open the first-time password modal');
  assert.ok(boot > modal, 'Google login must only boot the app after the gate branch');
  assert.match(body, /return;\s*}\s*if \(typeof window\.bootAfterLogin/);
});

test('persisted first-login session is stopped before web bootstrap', () => {
  const source = read('js/14_app.js');
  const sessionStart = source.indexOf('if (webSession && webSession.session_token)');
  const bootstrapStart = source.indexOf('// ── Step 3: Bootstrap via n8n');
  assert.notEqual(sessionStart, -1);
  assert.ok(bootstrapStart > sessionStart);
  const block = source.slice(sessionStart, bootstrapStart);
  assert.match(block, /if \(webSession\.must_change_password\)/);
  assert.match(block, /window\.openChangePasswordModal\(\{ first_time: true \}\)/);
  assert.match(block, /return;/);
});

test('normal teacher/card login keeps its existing first-time password gate', () => {
  const source = read('js/00_landing.js');
  const start = source.indexOf('window.completeWebLogin = function (result)');
  const end = source.indexOf('\nwindow.handleTeacherCardQuery', start);
  assert.notEqual(start, -1);
  const body = source.slice(start, end);
  assert.match(body, /if \(result\.must_change_password\)\s*\{\s*_setTeacherAuthPending\(true\);\s*openChangePasswordModal\(\{ first_time: true \}\);/);
  assert.ok(body.indexOf('openChangePasswordModal({ first_time: true })') < body.indexOf('window.bootAfterLogin'));
});

test('changed auth scripts use refreshed cache-busting versions', () => {
  const index = read('index.html');
  assert.match(index, /js\/19_google_auth\.js\?v=20261204a/);
  assert.match(index, /js\/14_app\.js\?v=20261116a/);
});

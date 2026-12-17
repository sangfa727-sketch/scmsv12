const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('New landing is the default and the old landing stays behind one flag', () => {
  const config = read('js/01_config.js');
  assert.match(config, /SCMS_CONFIG\.NEW_LANDING_ENABLED = true/);
  assert.match(config, /window\.isNewLandingEnabled/);
});

test('New landing shows only Google and email, with logo, language and headline', () => {
  const js = read('js/00_landing.js');
  const start = js.indexOf('const _newLanding');
  const oldStart = js.indexOf('<div class="landing-shell">', start);
  assert.ok(start > -1 && oldStart > start, 'new landing template precedes old landing template');
  const newLanding = js.slice(start, oldStart);
  assert.match(newLanding, /landing-shell-v2/);
  assert.match(newLanding, /landing-logo-mark/);
  assert.match(newLanding, /landingLangPicker/);
  assert.match(newLanding, /landing\.title/);
  assert.match(newLanding, /landing\.subtitle/);
  assert.match(newLanding, /googleSignInBtn/);
  assert.match(newLanding, /showEmailSignInScreen\(\)/);
  assert.match(newLanding, /landing\.emailLink/);
  // Removed from the new landing only: Telegram sign-in, register, join, parents, teacher-ID login.
  assert.doesNotMatch(newLanding, /startTelegramLogin|openTelegramCommand|register_school|register_teacher|landing\.parentQ|openWebLoginModal/);
});

test('Old landing and Telegram auth logic remain in code for re-connecting later', () => {
  const js = read('js/00_landing.js');
  assert.match(js, /startTelegramLogin/);
  assert.match(js, /openTelegramCommand\('register_school'\)/);
  assert.match(js, /landing\.parentQ/);
  assert.match(js, /pendingToken && !_newLanding/);
});

test('New landing styles exist', () => {
  const css = read('style.css');
  assert.match(css, /\.landing-shell-v2 \{/);
  assert.match(css, /\.landing-v2-card \{/);
  assert.match(css, /\.landing-btn-email \{/);
});

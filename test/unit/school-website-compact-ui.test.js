const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('School Website is easy to enter from the sidebar and easy to leave', () => {
  const sidebar = read('js/17_sidebar.js');
  const studio = read('school-website/create.html');
  // Entry: chevron affordance, drawer closes, double-tap guard, then navigate.
  assert.match(sidebar, /sidebar-item-website/);
  assert.match(sidebar, /sidebar-item-chevron/);
  assert.match(sidebar, /openSchoolWebsite\(this\)/);
  assert.match(sidebar, /window\.openSchoolWebsite/);
  assert.match(sidebar, /dataset\.navigating/);
  assert.match(sidebar, /school-website\/create\.html/);
  // Exit: an always-visible back link in the Studio header and on the
  // access gate, so users are never trapped on the Studio page.
  assert.match(studio, /class="back-to-scms" href="\.\.\/index\.html"/);
  assert.match(studio, /class="gate-back" href="\.\.\/index\.html"/);
});

test('Website Studio header and guide are compact, actions in priority order', () => {
  const studio = read('school-website/create.html');
  const css = read('school-website/create.css');
  const js = read('school-website/create.js');
  // One slim guide bar replaces the stacked template/content strips.
  assert.match(studio, /class="guide-bar"/);
  assert.match(studio, /id="templateName"/);
  assert.match(studio, /id="fieldProgressFill"/);
  assert.doesNotMatch(studio, /class="template-strip"/);
  assert.doesNotMatch(studio, /class="content-strip"/);
  // Publish is ordered first on mobile so it never hides off-screen.
  assert.match(css, /#publishButton\{order:-1\}/);
  assert.match(css, /\.guide-bar\{/);
  assert.match(css, /scroll-margin-top:calc\(var\(--ws-header-h\)/);
  // Progress fill and preview aria state stay in sync with the UI.
  assert.match(js, /fieldProgressFill/);
  assert.match(js, /previewToggle"\)\.setAttribute\("aria-expanded","false"\)/);
});

test('public school website page has clear CTAs that hide when unpublished', () => {
  const page = read('school-website/index.html');
  const css = read('school-website/styles.css');
  const app = read('school-website/app.js');
  assert.match(page, /id="heroActions"/);
  assert.match(page, /Apply for admission/);
  assert.match(css, /\.cta-primary\{/);
  assert.match(css, /scroll-margin-top:calc\(var\(--site-header-h\)/);
  assert.match(app, /heroActions\.hidden=true/);
});

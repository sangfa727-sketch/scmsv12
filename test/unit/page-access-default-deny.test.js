'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');

const root = path.join(__dirname, '../..');
const appSource = fs.readFileSync(path.join(root, 'js/14_app.js'), 'utf8');
const sidebarSource = fs.readFileSync(path.join(root, 'js/17_sidebar.js'), 'utf8');
const moreSource = fs.readFileSync(path.join(root, 'js/12_more.js'), 'utf8');

function createPageAccessChecker(app) {
  const map = appSource.match(/const PAGE_PERMISSION = Object\.freeze\(\{[\s\S]*?\}\);/);
  const exempt = appSource.match(/const PAGE_ACCESS_EXEMPT = new Set\(\[[^\]]*\]\);/);
  const gate = appSource.match(/function _pageAccessAllowed\(pageId\) \{[\s\S]*?\n\}/);
  assert.ok(map, 'PAGE_PERMISSION map must exist');
  assert.ok(exempt, 'explicit utility-page allowlist must exist');
  assert.ok(gate, 'page access gate must exist');
  return vm.runInNewContext(
    `${map[0]}\n${exempt[0]}\n${gate[0]}\n_pageAccessAllowed`,
    { window: { APP: app, isSchoolWebsiteEnabled: () => true } }
  );
}

test('daily page requires daily_report.view, not edit or delete', () => {
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: ['daily_report.view'] })('daily'), true);
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: ['daily_report.edit'] })('daily'), false);
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: ['daily_report.delete'] })('daily'), false);
});

test('every previously unmapped data module uses its verified view permission', () => {
  const cases = [
    ['incidents', 'incident.view'],
    ['parents', 'communication.view'],
    ['timetable', 'timetable.view'],
    ['summary', 'report_card.view'],
  ];
  for (const [page, permission] of cases) {
    assert.equal(createPageAccessChecker({ platform: 'web', permissions: [permission] })(page), true, page);
    assert.equal(createPageAccessChecker({ platform: 'web', permissions: [] })(page), false, page);
  }
});

test('unknown page identifiers fail closed even for administrator sessions', () => {
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: [] })('not-a-real-page'), false);
  assert.equal(createPageAccessChecker({ platform: 'web', is_admin: true, permissions: [] })('not-a-real-page'), false);
});

test('billing accepts either global or class-scoped read permission', () => {
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: ['billing.view'] })('billing'), true);
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: ['billing.class.view'] })('billing'), true);
  assert.equal(createPageAccessChecker({ platform: 'web', permissions: [] })('billing'), false);
});

test('only explicitly declared utility pages bypass module permissions', () => {
  const check = createPageAccessChecker({ platform: 'web', permissions: [] });
  assert.equal(check('more'), true);
  assert.equal(check('chat'), true);
  assert.equal(check('unknown'), false);
});

test('sidebar and More module navigation share the central permission gate', () => {
  assert.match(sidebarSource, /window\.canAccessPage\(pageId\) === true/);
  assert.match(moreSource, /window\.canAccessPage\(m\.id\) === true/);
  assert.match(moreSource, /window\.canAccessPage\(id\) === true/);
  assert.match(moreSource, /window\.canAccessPage\(pageId\) !== true/);
});

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const api = fs.readFileSync(path.join(__dirname, '../../js/02F_api_billing.js'), 'utf8');
const ui = fs.readFileSync(path.join(__dirname, '../../js/21_billing.js'), 'utf8');

test('inactive Fee Catalog listing is a separate admin-only API', () => {
  assert.match(api, /rpc_get_inactive_fee_items/);
  assert.match(ui, /_billingIsCatalogAdmin\(\) \|\| !_billingCanManageFees\(\)/);
  assert.match(ui, /API\.getInactiveFeeItems\(\)/);
});

test('restore reactivates through existing audited Fee Item update API', () => {
  assert.match(ui, /API\.updateFeeItem\(id, \{ is_active: true \}\)/);
  assert.match(ui, /_renderFeeItemsList\(\)/);
  assert.match(ui, /_loadInactiveFeeItems\(\)/);
});

test('normal invoice Fee Item picker continues to use active-only catalog cache', () => {
  assert.match(api, /rpc_get_fee_items/);
  assert.match(ui, /_billingFeeItems\.map\(f =>/);
  assert.doesNotMatch(ui, /getInactiveFeeItems\(\).*_pickCatalogItem/s);
});

test('Fee Item create preserves the existing recurring default but allows opting out', () => {
  assert.match(ui, /id="fiRecurring" type="checkbox" checked/);
  assert.match(ui, /is_recurring: document\.getElementById\('fiRecurring'\)\?\.checked === true/);
  assert.doesNotMatch(ui, /is_recurring: true,/);
});

test('Fee Item editing is permission-guarded and uses the existing update API', () => {
  const start = ui.indexOf('window._openEditFeeItem = function(id) {');
  const saveStart = ui.indexOf('window._saveEditFeeItem = async function(id) {');
  const saveEnd = ui.indexOf('\n};', saveStart);
  assert.ok(start >= 0 && saveStart > start && saveEnd > saveStart);
  const openHandler = ui.slice(start, saveStart);
  const saveHandler = ui.slice(saveStart, saveEnd);
  assert.ok(openHandler.includes('if (!_billingCanManageFees())'));
  assert.ok(saveHandler.includes('if (!_billingCanManageFees())'));
  assert.ok(saveHandler.includes('API.updateFeeItem(id'));
  assert.ok(saveHandler.includes("document.getElementById('fiEditRecurring')?.checked === true"));
  assert.ok(saveHandler.includes('Number.isFinite(amount)'));
  assert.ok(saveHandler.includes('!rawAmount'));
  assert.match(ui, /_openEditFeeItem\(\$\{f\.id\}\)/);
});

test('Billing global admin bypass is restricted to database admin roles', () => {
  assert.match(ui, /function _billingIsCatalogAdmin\(\)[\s\S]*role === 'admin' \|\| role === 'super_admin'/);
  assert.match(ui, /function _billingIsAdmin\(\) \{ return _billingIsCatalogAdmin\(\); \}/);
  assert.doesNotMatch(ui, /function _billingIsAdmin\(\) \{ return !!window\.APP\?\.is_admin; \}/);
});

test('Billing class picker uses assigned classes for non-admins and school classes for admins', () => {
  assert.match(ui, /Array\.isArray\(app\.assigned_classes\) \? app\.assigned_classes : \[\]/);
  assert.match(ui, /String\(app\.teacher_classes \|\| ''\)\.split\(','\)/);
  assert.match(ui, /return _billingIsAdmin\(\) \? \['All', \.\.\.unique\] : unique/);
  assert.doesNotMatch(ui, /window\.APP\?\.billing_classes/);
});


test('Billing role and class helpers execute correctly for real bootstrap shapes', () => {
  const start = ui.indexOf('function _billingIsCatalogAdmin() {');
  const end = ui.indexOf('\\nlet _billingLoadedOnce', start);
  assert.ok(start >= 0 && end > start, 'billing helper block is present');
  const helperSource = ui.slice(start, end);
  const evaluate = (APP) => vm.runInNewContext(
    helperSource + '\\n;({ _billingIsAdmin, _billingAllowedClasses })',
    { window: { APP } }
  );

  for (const role of ['admin', 'super_admin', 'Super Admin', 'super-admin']) {
    assert.equal(evaluate({ teacher_role: role })._billingIsAdmin(), true, role);
  }
  for (const role of ['Principal', 'HT', 'school_coordinator', 'teacher']) {
    assert.equal(evaluate({ teacher_role: role, is_admin: true })._billingIsAdmin(), false, role);
  }

  assert.deepEqual(
    Array.from(evaluate({ teacher_role: 'teacher', assigned_classes: [
      { class_name: 'Grade 2' }, { class_name: 'Grade 1' }, { class_name: 'Grade 2' }, { class_name: '  ' }
    ] })._billingAllowedClasses()),
    ['Grade 1', 'Grade 2']
  );
  assert.deepEqual(
    Array.from(evaluate({ teacher_role: 'admin', teacher_classes: 'Grade 3,Grade 1,Grade 3' })._billingAllowedClasses()),
    ['All', 'Grade 1', 'Grade 3']
  );
});

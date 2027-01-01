const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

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

'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../../js/21_billing.js'), 'utf8');

test('Fee Item edit UI uses the existing update API and keeps permission guards', () => {
  const start = source.indexOf('window._openEditFeeItem = function(id) {');
  const saveStart = source.indexOf('window._saveEditFeeItem = async function(id) {');
  const saveEnd = source.indexOf('\n};', saveStart);
  assert.ok(start >= 0 && saveStart > start && saveEnd > saveStart);
  const openHandler = source.slice(start, saveStart);
  const saveHandler = source.slice(saveStart, saveEnd);
  assert.ok(openHandler.includes("if (!_billingCanManageFees())"));
  assert.ok(saveHandler.includes("if (!_billingCanManageFees())"));
  assert.ok(saveHandler.includes('API.updateFeeItem(id'));
  assert.ok(saveHandler.includes("document.getElementById('fiEditRecurring')?.checked === true"));
  assert.ok(saveHandler.includes('Number.isFinite(amount)'));
  assert.ok(saveHandler.includes('!rawAmount'));
  assert.ok(openHandler.includes('item.category].filter(Boolean)'));
});

test('Fee Item manager exposes edit and retains delete controls', () => {
  assert.match(source, /_openEditFeeItem\(\$\{f\.id\}\)/);
  assert.match(source, /_confirmDeleteFeeItem\(\$\{f\.id\}\)/);
});

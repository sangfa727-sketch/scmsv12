'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const source = fs.readFileSync(path.join(__dirname, '../../js/21_billing.js'), 'utf8');

test('Fee Item form exposes existing recurring flag and preserves the legacy default', () => {
  assert.match(source, /id="fiRecurring" type="checkbox" checked/);
  assert.match(source, /is_recurring: document\.getElementById\('fiRecurring'\)\?\.checked === true/);
  assert.doesNotMatch(source, /is_recurring: true,/);
});

test('Fee Item recurring choice remains protected by the existing fee-management gate', () => {
  const start = source.indexOf('window._saveNewFeeItem = async function() {');
  const end = source.indexOf('\n};', start);
  assert.ok(start >= 0 && end > start, 'Fee Item save handler must exist');
  const handler = source.slice(start, end);
  assert.ok(handler.includes("if (!_billingCanManageFees())"), 'save must retain its permission guard');
  assert.ok(handler.includes("API.addFeeItem({"), 'save must continue through the existing API');
});

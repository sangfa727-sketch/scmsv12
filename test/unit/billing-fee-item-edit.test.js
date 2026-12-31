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

const api = fs.readFileSync(path.join(__dirname, '../../js/02F_api_billing.js'), 'utf8');
const locale = fs.readFileSync(path.join(__dirname, '../../js/00a_locales_en.js'), 'utf8');

test('Fee Item edit API preserves the existing RPC parameter contract', () => {
  const start = api.indexOf('async updateFeeItem(id, data) {');
  const end = api.indexOf('async deleteFeeItem(id)', start);
  assert.ok(start >= 0 && end > start);
  const wrapper = api.slice(start, end);
  for (const field of ['p_session_token', 'p_id: id', 'p_name', 'p_category', 'p_default_amount', 'p_is_recurring', 'p_is_active']) {
    assert.ok(wrapper.includes(field), `missing RPC field: ${field}`);
  }
});

test('Fee Item edit success feedback uses an existing translation key', () => {
  assert.ok(source.includes("showToast(t('common.saved'))"));
  assert.match(locale, /['"]common\.saved['"]\s*:/);
});

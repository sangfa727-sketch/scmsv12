'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const billing = fs.readFileSync('js/21_billing.js', 'utf8');
const api = fs.readFileSync('js/02F_api_billing.js', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20270102090000_billing_invoice_cancel_workflow.sql', 'utf8');

test('Billing UI exposes Cancelled filter and cancellation action, not physical delete action', () => {
  assert.match(billing, /'Overdue', 'Cancelled'/);
  assert.match(billing, /_openCancelInvoice/);
  assert.match(billing, /_submitCancelInvoice/);
  assert.match(billing, /inv\.status !== 'Cancelled'/);
  assert.doesNotMatch(billing, /onclick="_confirmDeleteInvoice\(/);
});

test('Cancellation API sends session, invoice ID and reason to the guarded RPC', () => {
  assert.match(api, /rpc_cancel_invoice/);
  assert.match(api, /p_session_token:\s*_webSessionToken\(\)/);
  assert.match(api, /p_id:\s*id,\s*p_reason:\s*reason/);
});

test('Database cancellation is reasoned, tenant-scoped, payment-safe and audited', () => {
  assert.match(migration, /FOR UPDATE OF i/);
  assert.match(migration, /billing\.class\.write/);
  assert.match(migration, /cancellation_reason_required/);
  assert.match(migration, /registration_invoice_linked/);
  assert.match(migration, /FROM public\.payments p WHERE p\.invoice_id = p_id/);
  assert.match(migration, /billing\.invoice\.cancel/);
  assert.match(migration, /invoice_cancellation_required/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_cancel_invoice/);
});

test('All supported locales contain invoice cancellation labels and Cancelled status', () => {
  for (const file of [
    'js/00a_locales_en.js','js/00b_locales_my.js','js/00_locales_thai.js',
    'js/00_locales_jp.js','js/00d_locales_ms.js','js/00e_locales_km.js','js/00e_locales_zh.js'
  ]) {
    const source = fs.readFileSync(file, 'utf8');
    assert.match(source, /bill\.cancelInvoice/ , file);
    assert.match(source, /enum\.billStatus\.Cancelled/, file);
  }
});

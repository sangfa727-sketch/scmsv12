'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '../..');
const api = fs.readFileSync(path.join(root, 'js/02F_api_billing.js'), 'utf8');
const ui = fs.readFileSync(path.join(root, 'js/21_billing.js'), 'utf8');
const migration = fs.readFileSync(path.join(root, 'supabase/migrations/20270101000000_billing_payment_void_ledger.sql'), 'utf8');

test('Billing UI uses reasoned void API and never calls destructive payment delete', () => {
  assert.match(api, /rpc_void_payment/);
  assert.match(ui, /_openVoidPayment/);
  assert.match(ui, /_submitVoidPayment/);
  assert.match(ui, /API\.voidPayment\(paymentId, reason\)/);
  assert.match(ui, /p\.status === 'voided'/);
  assert.doesNotMatch(ui, /API\.deletePayment\(paymentId\)/);
  assert.match(ui, /reason\.length > 500/);
});

test('Payment void migration preserves rows and recalculates only posted payments', () => {
  assert.match(migration, /ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'posted'/);
  assert.match(migration, /status = 'posted'/);
  assert.match(migration, /status = 'voided'/);
  assert.match(migration, /void_reason/);
  assert.match(migration, /payment_already_voided/);
  assert.match(migration, /payment_void_required/);
  assert.doesNotMatch(migration, /DELETE FROM public\.payments/i);
});

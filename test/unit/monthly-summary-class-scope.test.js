'use strict';

const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const assert = require('node:assert/strict');

const migration = fs.readFileSync(path.join(__dirname, '../../supabase/migrations/20261218110000_monthly_summary_class_scope.sql'), 'utf8');

test('Monthly Summary RPC enforces tenant and per-class report_card.view authorization', () => {
  assert.match(migration, /JOIN public\.teachers t[\s\S]*t\.school_id = s\.school_id[\s\S]*t\.role = s\.role/);
  assert.match(migration, /s\.expires_at > now\(\)/);
  assert.match(migration, /x\.school_id = v_sess\.school_id/);
  assert.match(migration, /private\.web_has_permission\([\s\S]*'report_card\.view'[\s\S]*x\.class/);
  assert.match(migration, /COALESCE\(t\.must_change_password, false\) = false/);
  assert.match(migration, /'invalid_session'/);
});

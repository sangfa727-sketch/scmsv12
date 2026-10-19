const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const migration = fs.readFileSync(path.join(ROOT, 'supabase/migrations/20261018150000_parent_session_server_logout.sql'), 'utf8');
const portal = fs.readFileSync(path.join(ROOT, 'parent.html'), 'utf8');

test('parent logout RPC revokes only the presented bearer session and is idempotent', () => {
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.rpc_parent_logout\(p_session_token text\)/);
  assert.match(migration, /DELETE FROM public\.parent_sessions\s+WHERE session_token = p_session_token/);
  assert.match(migration, /nullif\(trim\(p_session_token\), ''\)/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.rpc_parent_logout\(text\) FROM PUBLIC/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_parent_logout\(text\) TO anon, authenticated/);
  assert.doesNotMatch(migration, /DELETE FROM public\.parent_sessions\s*;/);
});

test('Parent Portal sign-out calls server revocation before clearing local session', () => {
  assert.match(portal, /await rpc\('rpc_parent_logout', \{ p_session_token: sessionToken \}\)/);
  assert.match(portal, /localStorage\.removeItem\(sessionKey\(qrtoken\)\)/);
  assert.match(portal, /server could not revoke the session/i);
  assert.match(portal, /rpc_parent_logout/);
  assert.match(portal, /<button type="button" class="btn btn-secondary" id="signOutLink">/);
});

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const migration = fs.readFileSync(
  'supabase/migrations/20261119203237_grant_email_login_anon_execute.sql',
  'utf8'
);

test('email sign-in RPC is executable by anon without widening other client grants', () => {
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_email_login\(text, text, text\) TO anon;/i);
  assert.doesNotMatch(migration, /TO\s+PUBLIC\b/i);
  assert.doesNotMatch(migration, /TO\s+authenticated\b/i);
  assert.doesNotMatch(migration, /GRANT\s+EXECUTE\s+ON\s+ALL\s+FUNCTIONS/i);
});

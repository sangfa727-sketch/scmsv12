const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const historicalGrant = fs.readFileSync(
  'supabase/migrations/20261119203237_grant_email_login_anon_execute.sql',
  'utf8'
);
const gatewayMigration = fs.readFileSync(
  'supabase/migrations/20261217160000_auth_gateway_only_rpc_grants.sql',
  'utf8'
);

test('legacy email sign-in anon grant is superseded by the gateway-only permission boundary', () => {
  assert.match(historicalGrant, /GRANT EXECUTE ON FUNCTION public\\.rpc_email_login\\(text, text, text\\) TO anon;/i);
  assert.match(gatewayMigration, /REVOKE ALL ON FUNCTION public\\.rpc_email_login\\(text, text, text\\)\\s+FROM PUBLIC, anon, authenticated;/i);
  assert.match(gatewayMigration, /GRANT EXECUTE ON FUNCTION public\\.rpc_email_login\\(text, text, text\\)\\s+TO service_role;/i);
});

test('all credential RPCs used by teacher-auth are service-role only', () => {
  const functions = [
    'rpc_teacher_login',
    'rpc_teacher_login_by_login_name',
    'rpc_email_login',
    'rpc_email_signup',
    'rpc_teacher_card_login_start',
    'rpc_teacher_web_login',
  ];
  for (const name of functions) {
    assert.ok(gatewayMigration.includes('REVOKE ALL ON FUNCTION public.' + name + '('), name + ' must revoke browser execution');
    assert.ok(gatewayMigration.includes('GRANT EXECUTE ON FUNCTION public.' + name + '('), name + ' must retain service-role execution');
  }
  assert.match(gatewayMigration, /TO service_role;/i);
  assert.doesNotMatch(gatewayMigration, /GRANT EXECUTE ON FUNCTION[\\s\\S]{0,180}TO\\s+(?:PUBLIC|anon|authenticated)\\b/i);
});

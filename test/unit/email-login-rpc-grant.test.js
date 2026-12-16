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
  assert.ok(historicalGrant.includes('GRANT EXECUTE ON FUNCTION public.rpc_email_login(text, text, text) TO anon;'));
  const revoke = gatewayMigration.split(';').find((statement) =>
    statement.includes('REVOKE ALL ON FUNCTION public.rpc_email_login(text, text, text)')
  );
  const grant = gatewayMigration.split(';').find((statement) =>
    statement.includes('GRANT EXECUTE ON FUNCTION public.rpc_email_login(text, text, text)')
  );
  assert.ok(revoke && /FROM PUBLIC, anon, authenticated/i.test(revoke));
  assert.ok(grant && /TO service_role/i.test(grant));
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
  const statements = gatewayMigration.split(';');
  for (const name of functions) {
    const revoke = statements.find((statement) =>
      statement.includes('REVOKE ALL ON FUNCTION public.' + name + '(')
    );
    const grant = statements.find((statement) =>
      statement.includes('GRANT EXECUTE ON FUNCTION public.' + name + '(')
    );
    assert.ok(revoke && /FROM PUBLIC, anon, authenticated/i.test(revoke), name + ' must revoke browser execution');
    assert.ok(grant && /TO service_role/i.test(grant), name + ' must retain service-role execution');
  }
});

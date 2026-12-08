const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const edge = fs.readFileSync('supabase/functions/teacher-auth/index.ts', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261204130000_auth_rate_limit_foundation.sql', 'utf8');
const cardMigration = fs.readFileSync('supabase/migrations/20261208110000_teacher_card_auth_gateway_only.sql', 'utf8');

test('teacher auth gateway accepts only the explicitly supported auth actions', () => {
  assert.match(edge, /\["teacher_login", "email_login", "email_signup", "teacher_card_start", "teacher_card_login"\]/);
  assert.match(edge, /method_not_allowed/);
  assert.match(edge, /readBoundedJson/);
  assert.match(edge, /MAX_BODY_BYTES = 16 \* 1024/);
  assert.match(edge, /function validSecret\([\s\S]*?value\.length > 0 && value\.length <= maxLength/);
  assert.match(edge, /!validSecret\(password, 1024\)/);
});

test('auth rate limits use trusted client IP and HMAC-only identifiers', () => {
  assert.match(edge, /cf-connecting-ip/i);
  assert.doesNotMatch(edge, /headers\.get\([\"']x-forwarded-for/i);
  assert.match(edge, /HMAC/);
  assert.match(edge, /SUPABASE_SERVICE_ROLE_KEY/);
  assert.match(edge, /scms-auth:v1:/);
  assert.match(edge, /rate_limit_unavailable/);
  assert.match(edge, /if \(!clientIp\)[\s\S]{0,150}rate_limit_unavailable/);
});

test('login and signup requests are limited by IP and normalized identity before RPC', () => {
  assert.match(edge, /MAX_IP_LOGIN_ATTEMPTS = 60/);
  assert.match(edge, /MAX_IDENTITY_LOGIN_ATTEMPTS = 10/);
  assert.match(edge, /MAX_IP_SIGNUP_ATTEMPTS = 10/);
  assert.match(edge, /MAX_EMAIL_SIGNUP_ATTEMPTS = 3/);
  assert.match(edge, /identityKey = `login-name:\$\{loginName\.toLowerCase\(\)\}`/);
  assert.match(edge, /identityKey = `email-login:\$\{email\}`/);
  assert.match(edge, /identityKey = `email-signup:\$\{email\}`/);
  assert.ok(edge.indexOf('const identityLimitResult = await applyLimit') < edge.indexOf('const result = await callRpc'));
});

test('rate-limit and auth RPCs are called only with the service-role credential', () => {
  assert.match(edge, /rpc_auth_rate_limit/);
  assert.match(edge, /rpc_teacher_login_by_login_name/);
  assert.match(edge, /rpc_email_login/);
  assert.match(edge, /rpc_email_signup/);
  assert.match(edge, /rpc_teacher_card_login_start/);
  assert.match(edge, /rpc_teacher_web_login/);
  assert.match(edge, /"apikey": SERVICE_ROLE_KEY/);
  assert.match(edge, /"Authorization": `Bearer \$\{SERVICE_ROLE_KEY\}`/);
});

test('login errors are normalized to prevent account-state enumeration', () => {
  assert.match(edge, /Do not disclose whether an account exists or is inactive/);
  assert.match(edge, /error: "invalid_credentials"/);
  assert.match(edge, /Cache-Control/);
  assert.match(edge, /signup_unavailable/);
  assert.match(edge, /Keep the existing-account check from becoming an email enumeration oracle/);
});

test('database limiter is atomic, bounded, and inaccessible to browser roles', () => {
  assert.match(migration, /INSERT INTO private\.auth_rate_limits AS current_limit[\s\S]*ON CONFLICT \(key_hash\) DO UPDATE/);
  assert.match(migration, /p_window_seconds < 60 OR p_window_seconds > 86400/);
  assert.match(migration, /p_max_attempts < 1 OR p_max_attempts > 1000/);
  assert.match(migration, /LIMIT 1000/);
  assert.match(migration, /REVOKE ALL ON TABLE private\.auth_rate_limits[\s\S]*FROM PUBLIC, anon, authenticated/i);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.rpc_auth_rate_limit\(text, integer, integer\)[\s\S]*FROM PUBLIC, anon, authenticated/i);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_auth_rate_limit\(text, integer, integer\)[\s\S]*TO service_role/i);
});


const landing = fs.readFileSync('js/00_landing.js', 'utf8');
const googleAuth = fs.readFileSync('js/19_google_auth.js', 'utf8');

test('teacher login uses the rate-limited Edge Function gateway', () => {
  assert.match(landing, /callTeacherAuthGateway\('teacher_login'/);
  assert.doesNotMatch(landing, /\/rest\/v1\/rpc\/rpc_teacher_login_by_login_name/);
});

test('teacher card start and PIN login use the shared rate-limited gateway', () => {
  assert.match(landing, /callTeacherAuthGateway\('teacher_card_start'/);
  assert.match(landing, /callTeacherAuthGateway\('teacher_card_login'/);
  assert.doesNotMatch(landing, /p_card_token|cardToken: token/);
  assert.doesNotMatch(landing, /\/rest\/v1\/rpc\/rpc_teacher_card_login_start/);
  assert.doesNotMatch(landing, /\/rest\/v1\/rpc\/rpc_teacher_web_login/);
  assert.match(edge, /MAX_TEACHER_CARD_ATTEMPTS = 5/);
  assert.match(edge, /identityKey = `teacher-card-start:\$\{cardToken\}`/);
  assert.match(edge, /getTeacherCardIdForChallenge/);
  assert.match(edge, /identityKey = `teacher-card-login:\$\{cardId\}`/);
  assert.match(edge, /p_challenge: challenge/);
});

test('email login and signup use the shared auth gateway without browser RPC credentials', () => {
  assert.match(googleAuth, /callTeacherAuthGateway\('email_login'/);
  assert.match(googleAuth, /callTeacherAuthGateway\('email_signup'/);
  assert.doesNotMatch(googleAuth, /\/rest\/v1\/rpc\/rpc_email_(?:login|signup)/);
  assert.match(landing, /functions\/v1\/teacher-auth/);
  assert.match(landing, /headers: \{ 'Content-Type': 'application\/json' \}/);
  assert.doesNotMatch(landing, /callTeacherAuthGateway[\s\S]{0,500}SUPABASE_ANON/);
});

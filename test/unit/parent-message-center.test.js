const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync('parent.html', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261209110000_parent_portal_message_center.sql', 'utf8');

test('Parent Portal HTML inline scripts remain syntactically valid', () => {
  const scripts = [...html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)]
    .map(match => match[1].trim())
    .filter(Boolean);
  assert.ok(scripts.length >= 2, 'expected the Parent Portal inline scripts');
  scripts.forEach((source, index) => {
    assert.doesNotThrow(() => new vm.Script(source, { filename: 'parent.html:inline-' + index }));
  });
});

test('Parent Portal dashboard shows a compact message entry instead of inline message history', () => {
  assert.match(html, /id="openParentMessagesBtn"/);
  assert.match(html, /id="parentUnreadBadge"/);
  assert.match(html, /aria-haspopup="dialog"/);
  assert.doesNotMatch(html, /parent_messages\.map\(/);
  assert.match(html, /window\.openParentMessages = async function/);
});

test('Parent message history is paginated, escaped, and marks a message read only when opened', () => {
  assert.match(html, /p_limit: 50/);
  assert.match(html, /p_before_created_at: last\?\.created_at/);
  assert.match(html, /rpc_parent_mark_message_read/);
  assert.match(html, /p_message_id: String\(row\.id\)/);
  assert.match(html, /esc\(selected\.message_preview/);
  assert.match(html, /event\.key === 'Escape'/);
  assert.match(html, /data-action="load-more"/);
});

test('Parent message read state is private and accessible only through session-bound RPCs', () => {
  assert.match(migration, /CREATE TABLE IF NOT EXISTS public\.parent_message_reads/);
  assert.match(migration, /ALTER TABLE public\.parent_message_reads ENABLE ROW LEVEL SECURITY/);
  assert.match(migration, /REVOKE ALL ON TABLE public\.parent_message_reads FROM PUBLIC, anon, authenticated/);
  assert.match(migration, /lower\(btrim\(ps\.parent_email\)\) AS parent_email/);
  assert.match(migration, /ps\.expires_at > now\(\)/);
  assert.match(migration, /st\.status = 'Active'/);
  assert.match(migration, /sc\.status = 'active'/);
  assert.match(migration, /lower\(btrim\(st\.parent_email\)\) = lower\(btrim\(ps\.parent_email\)\)/);
  assert.match(migration, /ON CONFLICT \(school_id, parent_email, message_id\) DO NOTHING/);
  assert.match(migration, /REVOKE EXECUTE ON FUNCTION public\.rpc_parent_mark_message_read\(text, bigint\)[\s\S]*?FROM PUBLIC, authenticated/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.rpc_parent_mark_message_read\(text, bigint\)[\s\S]*?TO anon, service_role/);
  assert.doesNotMatch(migration, /p_parent_id|p_student_id/);
});

-- AI chat context isolation: tenant and teacher scope come from the session only.
BEGIN;
SELECT plan(5);

INSERT INTO schools (school_id, school_name, status) VALUES
  ('sch-ai-a', 'AI Context School A', 'active'),
  ('sch-ai-b', 'AI Context School B', 'active');

INSERT INTO teachers (teacher_id, school_id, teacher_name, password_hash, status) VALUES
  ('T-AI-A1', 'sch-ai-a', 'Teacher A1', crypt('pw', gen_salt('bf')), 'active'),
  ('T-AI-A2', 'sch-ai-a', 'Teacher A2', crypt('pw', gen_salt('bf')), 'active'),
  ('T-AI-B1', 'sch-ai-b', 'Teacher B1', crypt('pw', gen_salt('bf')), 'active');

INSERT INTO app_web_sessions (session_token, teacher_id, school_id, expires_at) VALUES
  ('tok-ai-a1', 'T-AI-A1', 'sch-ai-a', now() + interval '1 day'),
  ('tok-ai-a2', 'T-AI-A2', 'sch-ai-a', now() + interval '1 day'),
  ('tok-ai-b1', 'T-AI-B1', 'sch-ai-b', now() + interval '1 day');

INSERT INTO public.chat_messages (school_id, channel, teacher_id, teacher_name, text) VALUES
  ('sch-ai-a', 'staff', 'T-AI-A1', 'Teacher A1', 'PRIVATE_A1'),
  ('sch-ai-a', 'staff', 'T-AI-A2', 'Teacher A2', 'PRIVATE_A2'),
  ('sch-ai-b', 'staff', 'T-AI-B1', 'Teacher B1', 'PRIVATE_B1');

SELECT is(
  jsonb_array_length(public.rpc_get_ai_chat_context('tok-ai-a1')->'rows'),
  1,
  'Teacher A1 receives only one own-context row, not another teacher in the same school'
);

SELECT is(
  public.rpc_get_ai_chat_context('tok-ai-a1')->'rows'->0->>'text',
  'PRIVATE_A1',
  'Teacher A1 context contains only Teacher A1 message'
);

SELECT is(
  public.rpc_get_ai_chat_context('tok-ai-a2')->'rows'->0->>'text',
  'PRIVATE_A2',
  'Teacher A2 context is isolated from Teacher A1 in the same school'
);

SELECT is(
  public.rpc_get_ai_chat_context('tok-ai-b1')->'rows'->0->>'text',
  'PRIVATE_B1',
  'School B teacher receives only School B teacher context'
);

SELECT is(
  public.rpc_get_ai_chat_context('invalid-token')->>'error',
  'invalid_session',
  'Invalid session is rejected without returning chat context'
);

SELECT * FROM finish();
ROLLBACK;

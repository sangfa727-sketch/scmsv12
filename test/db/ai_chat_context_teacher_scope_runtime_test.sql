-- Runtime assertions for teacher-scoped AI chat context.
BEGIN;

INSERT INTO public.schools (school_id, school_name, status) VALUES
  ('sch-ai-a', 'AI Context School A', 'active'),
  ('sch-ai-b', 'AI Context School B', 'active');

INSERT INTO public.teachers (teacher_id, school_id, teacher_name, password_hash, status) VALUES
  ('T-AI-A1', 'sch-ai-a', 'Teacher A1', 'test-hash', 'active'),
  ('T-AI-A2', 'sch-ai-a', 'Teacher A2', 'test-hash', 'active'),
  ('T-AI-B1', 'sch-ai-b', 'Teacher B1', 'test-hash', 'active');

INSERT INTO public.app_web_sessions (session_token, teacher_id, school_id, expires_at) VALUES
  ('tok-ai-a1', 'T-AI-A1', 'sch-ai-a', now() + interval '1 day'),
  ('tok-ai-a2', 'T-AI-A2', 'sch-ai-a', now() + interval '1 day'),
  ('tok-ai-b1', 'T-AI-B1', 'sch-ai-b', now() + interval '1 day');

INSERT INTO public.chat_messages (school_id, channel, teacher_id, teacher_name, text) VALUES
  ('sch-ai-a', 'staff', 'T-AI-A1', 'Teacher A1', 'PRIVATE_A1'),
  ('sch-ai-a', 'staff', 'T-AI-A2', 'Teacher A2', 'PRIVATE_A2'),
  ('sch-ai-b', 'staff', 'T-AI-B1', 'Teacher B1', 'PRIVATE_B1');

DO $assertions$
DECLARE
  v jsonb;
BEGIN
  v := public.rpc_get_ai_chat_context('tok-ai-a1');
  IF v->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v->'rows') <> 1
     OR v->'rows'->0->>'text' IS DISTINCT FROM 'PRIVATE_A1' THEN
    RAISE EXCEPTION 'Teacher A1 context was not isolated: %', v;
  END IF;

  v := public.rpc_get_ai_chat_context('tok-ai-a2');
  IF v->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v->'rows') <> 1
     OR v->'rows'->0->>'text' IS DISTINCT FROM 'PRIVATE_A2' THEN
    RAISE EXCEPTION 'Teacher A2 context was not isolated: %', v;
  END IF;

  v := public.rpc_get_ai_chat_context('tok-ai-b1');
  IF v->>'ok' IS DISTINCT FROM 'true'
     OR jsonb_array_length(v->'rows') <> 1
     OR v->'rows'->0->>'text' IS DISTINCT FROM 'PRIVATE_B1' THEN
    RAISE EXCEPTION 'School B context was not isolated: %', v;
  END IF;

  v := public.rpc_get_ai_chat_context('invalid-token');
  IF v->>'ok' IS DISTINCT FROM 'false'
     OR v->>'error' IS DISTINCT FROM 'invalid_session'
     OR v ? 'rows' THEN
    RAISE EXCEPTION 'Invalid session did not fail closed: %', v;
  END IF;

  v := public.rpc_get_ai_chat_context('tok-ai-a1');
  IF (v->'rows'->0) ? 'school_id' OR (v->'rows'->0) ? 'teacher_id' THEN
    RAISE EXCEPTION 'RPC returned unnecessary identity fields: %', v;
  END IF;
END
$assertions$;

ROLLBACK;

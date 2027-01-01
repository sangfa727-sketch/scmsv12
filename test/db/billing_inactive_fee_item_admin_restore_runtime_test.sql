\set ON_ERROR_STOP on
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE TABLE public.app_web_sessions(session_token text,school_id text,teacher_id text,role text,expires_at timestamptz);
CREATE TABLE public.teachers(teacher_id text,school_id text,role text,status text,must_change_password boolean);
CREATE TABLE public.fee_items(id bigint,school_id text,name text,category text,default_amount numeric,is_recurring boolean,is_active boolean,created_at timestamptz);
INSERT INTO app_web_sessions VALUES
 ('admin-a','school-a','teacher-a','admin',now()+interval '1 hour'),
 ('teacher-a','school-a','teacher-b','teacher',now()+interval '1 hour'),
 ('admin-b','school-b','teacher-c','admin',now()+interval '1 hour');
INSERT INTO teachers VALUES
 ('teacher-a','school-a','admin','active',false),
 ('teacher-b','school-a','teacher','active',false),
 ('teacher-c','school-b','admin','active',false);
CREATE FUNCTION public._billing_admin_session(p_session_token text)
RETURNS TABLE(v_school_id text,v_teacher_id text)
LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog','pg_temp'
AS $
 SELECT s.school_id,s.teacher_id
 FROM public.app_web_sessions s
 JOIN public.teachers t ON t.teacher_id=s.teacher_id AND t.school_id=s.school_id AND t.role=s.role
 WHERE s.session_token=p_session_token AND s.expires_at>now()
   AND t.status='active' AND coalesce(t.must_change_password,false)=false
   AND t.role IN ('admin','super_admin')
$;

INSERT INTO fee_items VALUES
 (1,'school-a','Inactive tuition','Tuition',100,true,false,now()),
 (2,'school-a','Active transport','Transport',50,false,true,now()),
 (3,'school-b','Other school fee','Tuition',200,true,false,now());

\i supabase/migrations/20270101130000_billing_inactive_fee_item_admin_restore.sql

DO $assert$
DECLARE v jsonb;
BEGIN
 v:=rpc_get_inactive_fee_items('admin-a');
 IF v->>'ok'<>'true' OR jsonb_array_length(v->'rows')<>1
    OR (v->'rows'->0->>'id')::bigint<>1 THEN
   RAISE EXCEPTION 'admin cannot see only own-school inactive items: %',v;
 END IF;
 v:=rpc_get_inactive_fee_items('teacher-a');
 IF v->>'ok'<>'false' OR v->>'error'<>'permission_denied' THEN
   RAISE EXCEPTION 'non-admin was allowed inactive catalog access: %',v;
 END IF;
 v:=rpc_get_inactive_fee_items('admin-b');
 IF v->>'ok'<>'true' OR jsonb_array_length(v->'rows')<>1
    OR (v->'rows'->0->>'id')::bigint<>3 THEN
   RAISE EXCEPTION 'school isolation failed: %',v;
 END IF;
 IF NOT has_function_privilege('anon','public.rpc_get_inactive_fee_items(text)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.rpc_get_inactive_fee_items(text)','EXECUTE')
 OR NOT has_function_privilege('service_role','public.rpc_get_inactive_fee_items(text)','EXECUTE')
 OR EXISTS(SELECT 1 FROM pg_proc p,LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
   WHERE p.oid='public.rpc_get_inactive_fee_items(text)'::regprocedure
   AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'inactive list RPC ACL invalid';
 END IF;
END
$assert$;

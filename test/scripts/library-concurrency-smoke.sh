#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:=127.0.0.1}"
: "${PGPORT:=5432}"
: "${PGUSER:=scms_library_test}"
: "${PGDATABASE:=scms_library_test}"
: "${PGPASSWORD:?PGPASSWORD must be set}"

psql_cmd=(psql -X -qAt -v ON_ERROR_STOP=1)
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

# Two simultaneous inserts with the same normalized title must serialize:
# exactly one succeeds and the other receives duplicate_title.
"${psql_cmd[@]}" -c "select public.rpc_add_book('session-a','Concurrent Duplicate Seed',null,null,null,1,null);" >/dev/null
"${psql_cmd[@]}" -c "select public.rpc_add_book('session-a','Concurrent   Duplicate Race',null,null,null,1,null);" >/dev/null
"${psql_cmd[@]}" -c "select public.rpc_add_book('session-a','Concurrent Duplicate Race',null,null,null,1,null);" >"$tmpdir/add1" &
pid1=$!
"${psql_cmd[@]}" -c "select public.rpc_add_book('session-a','  concurrent duplicate   race ',null,null,null,1,null);" >"$tmpdir/add2" &
pid2=$!
wait "$pid1"
wait "$pid2"
add_ok="$(jq -r 'select(.ok == true) | .ok' "$tmpdir/add1" "$tmpdir/add2" | wc -l | tr -d ' ')"
add_duplicate="$(jq -r 'select(.error == "duplicate_title") | .error' "$tmpdir/add1" "$tmpdir/add2" | wc -l | tr -d ' ')"
[[ "$add_ok" == "1" && "$add_duplicate" == "1" ]] || {
  echo "Concurrent duplicate-title race failed:"
  cat "$tmpdir/add1" "$tmpdir/add2"
  exit 1
}
dup_count="$("${psql_cmd[@]}" -c "select count(*) from public.library_books where school_id='school-a' and lower(regexp_replace(btrim(title),'[[:space:]]+',' ','g'))='concurrent duplicate race';")"
[[ "$dup_count" == "1" ]] || { echo "Expected one normalized title row, got $dup_count"; exit 1; }

# Two simultaneous checkout attempts against one available copy must produce
# one successful checkout, one no_copies_available response, and stock=0.
book_id="$("${psql_cmd[@]}" -c "select (public.rpc_add_book('session-a','Concurrent Checkout Race',null,null,null,1,null)->'book'->>'id');")"
"${psql_cmd[@]}" -c "select public.rpc_checkout_book('session-a',$book_id,'student-a',current_date+7,null);" >"$tmpdir/checkout1" &
pid1=$!
"${psql_cmd[@]}" -c "select public.rpc_checkout_book('session-a',$book_id,'student-a2',current_date+7,null);" >"$tmpdir/checkout2" &
pid2=$!
wait "$pid1"
wait "$pid2"
checkout_ok="$(jq -r 'select(.ok == true) | .ok' "$tmpdir/checkout1" "$tmpdir/checkout2" | wc -l | tr -d ' ')"
checkout_empty="$(jq -r 'select(.error == "no_copies_available") | .error' "$tmpdir/checkout1" "$tmpdir/checkout2" | wc -l | tr -d ' ')"
[[ "$checkout_ok" == "1" && "$checkout_empty" == "1" ]] || {
  echo "Concurrent checkout race failed:"
  cat "$tmpdir/checkout1" "$tmpdir/checkout2"
  exit 1
}
state="$("${psql_cmd[@]}" -c "select (select available_copies from public.library_books where id=$book_id)||':'||(select count(*) from public.library_checkouts where school_id='school-a' and book_id=$book_id and returned_date is null);")"
[[ "$state" == "0:1" ]] || { echo "Inventory/checkout invariant failed after race: $state"; exit 1; }

echo "Library concurrent duplicate-title and one-copy checkout race tests passed"

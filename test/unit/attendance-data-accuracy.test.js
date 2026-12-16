'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const attendance = fs.readFileSync('js/05_attendance.js', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261217170000_attendance_complete_roster.sql', 'utf8');

test('attendance UI never silently defaults an unmarked student to Present', () => {
  assert.doesNotMatch(attendance, /_attendMarks\[s\.student_id\]\s*\|\|\s*'P'/);
  assert.match(attendance, /attendanceStatusIsValid/);
  assert.match(attendance, /unmarkedStudents\.length/);
});

test('attendance draft clear and bulk mark preserve intentional draft state across rerenders', () => {
  assert.match(attendance, /Object\.prototype\.hasOwnProperty\.call\(_attendMarks/);
  assert.match(attendance, /Object\.fromEntries\(students\.map\(s => \[s\.student_id, null\]\)\)/);
  assert.match(attendance, /markAllAttend/);
  assert.match(attendance, /students\.forEach\(s => \{[\s\S]*?const status = _attendMarks\[s\.student_id\]/);
});

test('database attendance writer requires a complete active roster and explicit statuses', () => {
  assert.match(migration, /attendance_roster_incomplete/);
  assert.match(migration, /attendance_status_required/);
  assert.doesNotMatch(migration, /COALESCE[\s\S]{0,80}status[\s\S]{0,40}'P'/i);
  assert.ok(migration.indexOf('attendance_roster_incomplete') < migration.indexOf('DELETE FROM public.attendance'));
});

test('attendance note persistence cannot manufacture Present statuses', () => {
  const noteHandler = attendance.slice(attendance.indexOf('window.saveAttendNote'), attendance.indexOf('window.markAllAttend'));
  assert.match(noteHandler, /attendanceStatusIsValid/);
  assert.doesNotMatch(noteHandler, /row\?\.status\s*\|\|\s*'P'/);
});

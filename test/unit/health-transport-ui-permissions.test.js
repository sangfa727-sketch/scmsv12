const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const health = fs.readFileSync('js/23_health.js', 'utf8');
const transport = fs.readFileSync('js/25_transport.js', 'utf8');

test('Health write controls are hidden without health.edit and for inactive students', () => {
  assert.match(health, /permissions\.includes\('health\.edit'\)/);
  assert.match(health, /isInactive/);
  assert.match(health, /const canEdit = _healthCanEdit\(studentId\)/);
  assert.match(health, /\$\{canEdit \? `[^`]*_showEditHealthProfile/);
  assert.match(health, /\$\{canEdit \? `[^`]*_showAddVaccination/);
  assert.match(health, /\$\{canEdit \? `[^`]*_showAddHealthVisit/);
});

test('Every Health mutation entry point rechecks permission at action time', () => {
  const entrypoints = [
    'window._showEditHealthProfile = function(studentId)',
    'window._saveHealthProfile = async function(studentId)',
    'window._showAddVaccination = function(studentId)',
    'window._saveVaccination = async function(studentId)',
    'window._deleteVaccinationRow = function(id, studentId)',
    'window._showAddHealthVisit = function(studentId)',
    'window._saveHealthVisit = async function(studentId)',
    'window._deleteHealthVisitRow = function(id, studentId)'
  ];
  for (const entry of entrypoints) {
    const start = health.indexOf(entry);
    assert.notEqual(start, -1, `missing ${entry}`);
    assert.match(health.slice(start, start + 180), /_requireHealthEdit\(studentId\)/, `${entry} must recheck permission`);
  }
});

test('Transport route mutations require transport.manage and student assignment requires students.edit', () => {
  assert.match(transport, /_transportHasPermission\('transport\.manage'\)/);
  assert.match(transport, /_transportHasPermission\('students\.edit'\)/);
  const checks = [
    ['window.openNewRouteModal = function()', 'transport.manage'],
    ['window._saveNewRoute = async function()', 'transport.manage'],
    ['window._showEditRouteView = function(id)', 'transport.manage'],
    ['window._saveEditRoute = async function(id)', 'transport.manage'],
    ['window._showAssignStudentView = function(id)', 'students.edit'],
    ['window._saveAssignStudent = async function(routeId)', 'students.edit'],
    ['window._removeFromRoute = async function(studentId, routeId)', 'students.edit'],
    ['window._confirmDeleteRoute = function(id)', 'transport.manage']
  ];
  for (const [entry, permission] of checks) {
    const start = transport.indexOf(entry);
    assert.notEqual(start, -1, `missing ${entry}`);
    assert.ok(transport.slice(start, start + 180).includes(`_requireTransportPermission('${permission}')`), `${entry} must recheck ${permission}`);
  }
});

test('Transport detail hides controls that the current user cannot perform', () => {
  assert.match(transport, /const canManage = _transportHasPermission\('transport\.manage'\)/);
  assert.match(transport, /const canAssign = _transportHasPermission\('students\.edit'\)/);
  assert.match(transport, /\$\{canManage \? `[^`]*_showEditRouteView/);
  assert.match(transport, /\$\{canAssign \? `[^`]*_showAssignStudentView/);
});

test('Permission helpers enforce role, effective permission, and inactive-student rules at runtime', () => {
  function load(source, app, exportName) {
    const sandbox = { window: { APP: app }, module: { exports: {} }, showToast() {}, t(key) { return key; } };
    vm.runInNewContext(source + `\nmodule.exports = { ${exportName} };`, sandbox);
    return sandbox.module.exports[exportName];
  }
  const healthCanEdit = app => load(health, app, '_healthCanEdit');
  assert.equal(healthCanEdit({ teacher_role: 'teacher', permissions: [], students: [{ student_id: 'S1', status: 'Active' }] })('S1'), false);
  assert.equal(healthCanEdit({ teacher_role: 'school_coordinator', permissions: ['health.edit'], students: [{ student_id: 'S1', status: 'Active' }] })('S1'), true);
  assert.equal(healthCanEdit({ teacher_role: 'Principal', permissions: [], students: [{ student_id: 'S1', status: 'Active' }] })('S1'), false);
  assert.equal(healthCanEdit({ teacher_role: 'admin', permissions: [], students: [{ student_id: 'S1', status: 'Active' }] })('S1'), true);
  assert.equal(healthCanEdit({ teacher_role: 'admin', permissions: [], students: [{ student_id: 'S1', status: 'Inactive' }] })('S1'), false);

  const transportHasPermission = app => load(transport, app, '_transportHasPermission');
  assert.equal(transportHasPermission({ teacher_role: 'Principal', permissions: [] })('transport.manage'), false);
  assert.equal(transportHasPermission({ teacher_role: 'admin', permissions: [] })('transport.manage'), true);
  assert.equal(transportHasPermission({ teacher_role: 'teacher', permissions: ['students.edit'] })('students.edit'), true);
  assert.equal(transportHasPermission({ teacher_role: 'teacher', permissions: [] })('students.edit'), false);
});

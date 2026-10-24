const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const dashboard = fs.readFileSync('js/27_dashboard.js', 'utf8');
const loader = fs.readFileSync('js/02M_data_loader.js', 'utf8');
const html = fs.readFileSync('index.html', 'utf8');

test('dashboard loads student records independently and renders active-student and class totals', () => {
  assert.match(loader, /const safeDashboardLoad = \(name, loader\) => \(\) => Promise\.resolve\(\)/);
  assert.match(loader, /catch\(error => \{/);
  for (const source of ['students', 'timetable', 'attendance', 'homework', 'incidents', 'parentComms', 'leaveRequests']) {
    assert.match(loader, new RegExp(`safeDashboardLoad\\('${source}'`));
  }
  assert.match(loader, /students: values\[0\]/);
  assert.match(dashboard, /students: Array\.isArray\(data\.students\) \? data\.students : \[\]/);
  assert.match(dashboard, /const activeStudents = allStudents\.filter\(s => s\?\.status === 'Active'\)/);
  assert.match(dashboard, /const summaryClassCount = new Set\(summaryStudents\.map\(s => s\?\.class\)\.filter\(Boolean\)\)\.size/);
  assert.match(dashboard, /t\('students\.stat\.students'\)/);
  assert.match(dashboard, /t\('students\.stat\.classes'\)/);
});

test('dashboard asset URLs are version-busted so deployed browsers do not keep the old summary UI', () => {
  assert.match(html, /js\/02M_data_loader\.js\?v=20261025a/);
  assert.match(html, /js\/27_dashboard\.js\?v=20261025a/);
});

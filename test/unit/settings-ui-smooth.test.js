const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('Settings rows show one label with a compact chevron action, not duplicated text', () => {
  const js = read('js/15_settings.js');
  // Every settings action button carries the label only as aria-label.
  assert.match(js, /settings-action-chevron/);
  assert.doesNotMatch(js, /class="settings-action-button" onclick="openMyAccessSettings\(\)">\$\{t\('settings\.myAccess'\)\}<\/button>/);
  assert.doesNotMatch(js, /class="settings-action-button settings-action-primary" onclick="closeModal\(\(\) => openTeacherManager\(\)\)">\$\{t\('settings\.manageTeachers'\)\}<\/button>/);
});

test('Teacher Manager reveals in one paint and refreshes from a fresh cache without a spinner', () => {
  const js = read('js/15_settings.js');
  assert.match(js, /teacher-manager-sheet teacher-modal-preparing/);
  assert.match(js, /sheet\.classList\.add\('teacher-modal-ready'\)/);
  assert.match(js, /if \(_teacherManagerCacheFresh\(\)\) \{\s*\n\s*_renderTeacherList\(_teacherManagerCache\.rows\);/);
  // Edit modal reads the cached profile first; the full-list RPC is only the fallback.
  assert.match(js, /const cachedTeacher = _teacherProfileFromCache\(teacherId\);/);
});

test('Manage Access headings are clean text and loading shows skeleton rows', () => {
  const js = read('js/29_teacher_access.js');
  assert.doesNotMatch(js, /👥|📚|🔐/);
  assert.match(js, /teacher-access-skeleton/);
  assert.match(js, /aria-busy="true"/);
});

test('Permission rows use a wrapping flex layout and settings chevron CSS exists', () => {
  const css = read('style.css');
  assert.match(css, /\.teacher-access-sheet \.teacher-access-perm-row \{\s*\n\s*display: flex !important;/);
  assert.match(css, /\.settings-modal-sheet \.settings-action-button\.settings-action-chevron \{/);
  assert.match(css, /@keyframes settingsRowIn/);
  assert.match(css, /teacher-access-skeleton-row/);
});

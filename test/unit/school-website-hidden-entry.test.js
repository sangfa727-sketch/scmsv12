const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('School Website entry points are hidden behind one flag for now', () => {
  const config = read('js/01_config.js');
  const sidebar = read('js/17_sidebar.js');
  const more = read('js/12_more.js');
  // Default off; flipping SCHOOL_WEBSITE_ENABLED to true restores both entries.
  assert.match(config, /SCMS_CONFIG\.SCHOOL_WEBSITE_ENABLED = false/);
  assert.match(config, /window\.isSchoolWebsiteEnabled/);
  assert.match(sidebar, /if \(typeof window\.isSchoolWebsiteEnabled !== 'function' \|\| !window\.isSchoolWebsiteEnabled\(\)\) return false;/);
  assert.match(more, /const canManageWebsite = window\.isSchoolWebsiteEnabled\?\.\(\) === true &&/);
});

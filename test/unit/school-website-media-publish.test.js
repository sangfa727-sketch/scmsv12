const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('public website page is connected to the public content service', () => {
  const page = read('school-website/index.html');
  const admission = read('school-website/admission.html');
  // Configured (non-empty) HTTPS Supabase origin + public anon key; the
  // service-role key must never appear in public HTML.
  assert.match(page, /name="scms-public-website-api-base" content="https:\/\/[a-z0-9-]+\.supabase\.co"/);
  assert.match(page, /name="scms-public-website-anon-key" content="[^"]+"/);
  assert.match(admission, /name="scms-public-website-api-base" content="https:\/\/[a-z0-9-]+\.supabase\.co"/);
  assert.doesNotMatch(page + admission, /SUPABASE_SERVICE_ROLE|service_role_key/i);
});

test('Studio uploads logo, cover and gallery through the authorized website kind', () => {
  const html = read('school-website/create.html');
  const js = read('school-website/create.js');
  const edge = read('supabase/functions/upload-school-asset/index.ts');
  assert.match(html, /id="logoUploadButton"/);
  assert.match(html, /id="coverUploadButton"/);
  assert.match(html, /id="galleryItems"/);
  assert.match(html, /id="mediaFileInput" accept="image\/png,image\/jpeg,image\/webp"/);
  assert.match(js, /form\.append\("kind","website"\)/);
  assert.match(js, /functions\/v1\/upload-school-asset/);
  assert.match(js, /GALLERY_MAX=12/);
  assert.match(js, /logoUrl:state\.logoUrl/);
  // Edge Function authorizes website uploads via website.manage RPC and
  // binds the upload to the session school.
  assert.match(edge, /"website"\]/);
  assert.match(edge, /rpc_school_website_authorize/);
  assert.match(edge, /authorization\.school_id !== session\.school_id/);
});

test('draft media is server-validated to the school own website prefix', () => {
  const migration = read('supabase/migrations/20261213120000_school_website_media.sql');
  assert.match(migration, /'logoUrl', v_logo_url/);
  assert.match(migration, /'gallery', v_gallery/);
  assert.match(migration, /limit 12/);
  assert.match(migration, /rszgbryucqwmrdbsgwbb/); assert.match(migration, /v_actor\.school_id \|\| '\/website\//);
  assert.match(migration, /do not apply to production without explicit approval/i);
});

test('public page renders only safe school-assets media, premium gallery included', () => {
  const page = read('school-website/index.html');
  const app = read('school-website/app.js');
  const css = read('school-website/styles.css');
  assert.match(page, /id="galleryList"/);
  assert.match(app, /function safeMediaUrl/);
  assert.match(app, /school-assets/);
  assert.match(app, /renderGallery\(content\.gallery\)/);
  assert.match(app, /content\.logoUrl/);
  assert.match(app, /content\.coverUrl/);
  assert.match(css, /\.gallery-grid\{/);
  assert.match(css, /\.hero\.has-cover\{/);
});

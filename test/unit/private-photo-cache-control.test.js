const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

test('student and admission photo uploads do not set a year-long browser cache', () => {
  const upload = read('supabase/functions/upload-school-asset/index.ts');
  assert.ok(upload.includes('(kind === "student" || kind === "admission")'), 'sensitive photo kinds must be detected explicitly');
  assert.ok(upload.includes('? "max-age=300"'), 'student/admission photo cache lifetime must be limited to 5 minutes');
  assert.ok(upload.includes(': "public, max-age=31536000, immutable"'), 'public school branding assets must retain their existing long cache');
  assert.ok(upload.includes('"Cache-Control": (kind === "student" || kind === "admission")'), 'upload request must use the conditional cache policy');
});

test('photo cache lifetime remains aligned with signed URL lifetime', () => {
  const studentSigner = read('supabase/functions/student-photo-signed-urls/index.ts');
  const admissionSigner = read('supabase/functions/admission-photo-signed-urls/index.ts');
  assert.ok(studentSigner.includes('expiresIn: 300'), 'student signed URLs should remain 5 minutes');
  assert.ok(admissionSigner.includes('expiresIn: 300'), 'admission signed URLs should remain 5 minutes');
});

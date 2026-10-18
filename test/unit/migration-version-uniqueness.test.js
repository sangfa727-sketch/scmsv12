const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const migrationsDir = path.resolve(__dirname, '..', '..', 'supabase', 'migrations');
const timestampedMigrations = fs.readdirSync(migrationsDir)
  .filter((name) => /^\d{14}_.+\.sql$/.test(name));

test('timestamped migration version prefixes are unique', () => {
  const byVersion = new Map();
  for (const name of timestampedMigrations) {
    const version = name.slice(0, 14);
    const files = byVersion.get(version) || [];
    files.push(name);
    byVersion.set(version, files);
  }

  const duplicates = [...byVersion.entries()]
    .filter(([, files]) => files.length > 1)
    .map(([version, files]) => ({ version, files }));

  assert.deepEqual(
    duplicates,
    [],
    'Migration timestamp prefixes must be unique to avoid ambiguous ordering'
  );
});

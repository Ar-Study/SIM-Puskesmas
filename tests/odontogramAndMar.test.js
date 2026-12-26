import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationPath = join(__dirname, '..', 'supabase', 'migrations', '026_odontogram_and_mar.sql');

function readMigration() {
  return readFileSync(migrationPath, 'utf8');
}

describe('026_odontogram_and_mar.sql migration', () => {
  it('creates public.patient_odontograms table with required columns and multi-tenant FK', () => {
    const sql = readMigration();

    assert.match(sql, /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.patient_odontograms/i);
    assert.match(sql, /\bid\b/i);
    assert.match(
      sql,
      /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.patient_odontograms[\s\S]*?puskesmas_id\s+TEXT\s+NOT\s+NULL\s+REFERENCES\s+public\.puskesmas\s*\(\s*puskesmas_id\s*\)/i
    );
    assert.match(sql, /\bpatient_id\b/i);
    assert.match(sql, /\bvisit_id\b/i);
    assert.match(sql, /\btooth_code\b/i);
    assert.match(sql, /\bcondition\b/i);
    assert.match(sql, /\bnotes\b/i);
    assert.match(sql, /\brecorded_at\b/i);
    assert.match(sql, /\bcreated_by\b/i);
  });

  it('creates public.inpatient_medication_logs table with required columns and status CHECK constraint', () => {
    const sql = readMigration();

    assert.match(sql, /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.inpatient_medication_logs/i);
    assert.match(
      sql,
      /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.inpatient_medication_logs[\s\S]*?puskesmas_id\s+TEXT\s+NOT\s+NULL\s+REFERENCES\s+public\.puskesmas\s*\(\s*puskesmas_id\s*\)/i
    );
    assert.match(sql, /\badmission_id\b/i);
    assert.match(sql, /\bpatient_id\b/i);
    assert.match(sql, /\bdrug_name\b/i);
    assert.match(sql, /\bdosage\b/i);
    assert.match(sql, /\broute\b/i);
    assert.match(sql, /\bshift\b/i);
    assert.match(
      sql,
      /status[\s\S]*?CHECK\s*\(\s*status\s+IN\s*\(\s*'scheduled'\s*,\s*'given'\s*,\s*'held'\s*,\s*'refused'\s*\)\s*\)/i
    );
    assert.match(sql, /\bgiven_at\b/i);
    assert.match(sql, /\bgiven_by\b/i);
    assert.match(sql, /\bnotes\b/i);
  });

  it('enables RLS and defines multi-tenant policies on both tables', () => {
    const sql = readMigration();

    assert.match(sql, /ALTER\s+TABLE\s+public\.patient_odontograms\s+ENABLE\s+ROW\s+LEVEL\s+SECURITY/i);
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.patient_odontograms[\s\S]*?FOR\s+SELECT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.patient_odontograms[\s\S]*?FOR\s+INSERT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );

    assert.match(sql, /ALTER\s+TABLE\s+public\.inpatient_medication_logs\s+ENABLE\s+ROW\s+LEVEL\s+SECURITY/i);
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.inpatient_medication_logs[\s\S]*?FOR\s+SELECT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.inpatient_medication_logs[\s\S]*?FOR\s+INSERT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.inpatient_medication_logs[\s\S]*?FOR\s+UPDATE[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
  });
});

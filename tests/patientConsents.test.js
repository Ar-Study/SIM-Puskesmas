import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationPath = join(__dirname, '..', 'supabase', 'migrations', '023_patient_consents.sql');

function readMigration() {
  return readFileSync(migrationPath, 'utf8');
}

describe('023_patient_consents.sql migration', () => {
  it('creates public.patient_consents table with required columns and constraints', () => {
    const sql = readMigration();

    assert.match(sql, /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.patient_consents/i);
    assert.match(sql, /\bid\b/i);
    assert.match(sql, /puskesmas_id\s+TEXT\s+NOT\s+NULL\s+REFERENCES\s+public\.puskesmas\s*\(\s*puskesmas_id\s*\)/i);
    assert.match(sql, /\bpatient_id\b/i);
    assert.match(sql, /\bvisit_id\b/i);
    assert.match(
      sql,
      /consent_type[\s\S]*?CHECK\s*\(\s*consent_type\s+IN\s*\(\s*'general'\s*,\s*'informed_accept'\s*,\s*'informed_refuse'\s*\)\s*\)/i
    );
    assert.match(sql, /\bprocedure_name\b/i);
    assert.match(sql, /\bsigner_name\b/i);
    assert.match(sql, /\bsigner_relation\b/i);
    assert.match(sql, /\bwitness_name\b/i);
    assert.match(sql, /\bnotes\b/i);
    assert.match(sql, /\bsigned_at\b/i);
    assert.match(sql, /\bcreated_by\b/i);
  });

  it('enables RLS and defines multi-tenant SELECT and INSERT policies', () => {
    const sql = readMigration();

    assert.match(sql, /ALTER\s+TABLE\s+public\.patient_consents\s+ENABLE\s+ROW\s+LEVEL\s+SECURITY/i);
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.patient_consents[\s\S]*?FOR\s+SELECT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.patient_consents[\s\S]*?FOR\s+INSERT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
  });
});

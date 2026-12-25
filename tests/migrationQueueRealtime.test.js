import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationPath = join(__dirname, '..', 'supabase', 'migrations', '011_queue_calling_realtime.sql');

function readMigration() {
  return readFileSync(migrationPath, 'utf8');
}

describe('011_queue_calling_realtime.sql migration', () => {
  it('defines get_public_queue_display RPC with TEXT puskesmas_id, DATE queue_date, and expected return columns', () => {
    const sql = readMigration();

    assert.match(
      sql,
      /CREATE\s+OR\s+REPLACE\s+FUNCTION\s+public\.get_public_queue_display\s*\(\s*p_puskesmas_id\s+TEXT\s*,\s*p_queue_date\s+DATE\s+DEFAULT\s+CURRENT_DATE\s*\)/i
    );

    const expectedColumns = [
      /id\s+INTEGER/i,
      /queue_number\s+TEXT/i,
      /status\s+TEXT/i,
      /called_at\s+TIMESTAMPTZ/i,
      /created_at\s+TIMESTAMPTZ/i,
      /clinic_id\s+TEXT/i,
      /clinic_name\s+TEXT/i,
      /patient_name\s+TEXT/i,
      /call_times\s+INTEGER/i
    ];

    for (const pattern of expectedColumns) {
      assert.match(sql, pattern);
    }
  });

  it('joins queue_numbers, clinics, patients, and patient_visitations with multi-tenant & date filters and proper ordering', () => {
    const sql = readMigration();

    assert.match(sql, /FROM\s+public\.queue_numbers\s+q/i);
    assert.match(sql, /JOIN\s+public\.clinics\s+c\s+ON\s+c\.clinic_id\s*=\s*q\.clinic_id/i);
    assert.match(sql, /JOIN\s+public\.patients\s+p\s+ON\s+p\.patient_id\s*=\s*q\.patient_id/i);
    assert.match(sql, /JOIN\s+public\.patient_visitations\s+v\s+ON\s+v\.visit_id\s*=\s*q\.visit_id/i);
    assert.match(sql, /q\.puskesmas_id\s*=\s*p_puskesmas_id/i);
    assert.match(sql, /q\.queue_date\s*=\s*p_queue_date/i);
    assert.match(sql, /ORDER\s+BY\s+q\.called_at\s+DESC\s+NULLS\s+LAST\s*,\s*q\.created_at\s+ASC/i);
  });

  it('does not expose sensitive patient PII columns', () => {
    const sql = readMigration();

    assert.doesNotMatch(sql, /\bp\.(nik|address|phone|date_of_birth|insurance_number)\b/i);
  });

  it('uses SECURITY DEFINER and grants EXECUTE to anon and authenticated', () => {
    const sql = readMigration();

    assert.match(sql, /SECURITY\s+DEFINER/i);
    assert.match(
      sql,
      /GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.get_public_queue_display\s*\(\s*TEXT\s*,\s*DATE\s*\)\s+TO\s+anon\s*,\s*authenticated\s*;/i
    );
  });

  it('adds public.queue_numbers to supabase_realtime publication safely', () => {
    const sql = readMigration();

    assert.match(sql, /pg_publication_tables/i);
    assert.match(sql, /pubname\s*=\s*'supabase_realtime'/i);
    assert.match(sql, /schemaname\s*=\s*'public'/i);
    assert.match(sql, /tablename\s*=\s*'queue_numbers'/i);
    assert.match(sql, /ALTER\s+PUBLICATION\s+supabase_realtime\s+ADD\s+TABLE\s+public\.queue_numbers\s*;/i);
  });

  it('adds anon SELECT RLS policy on public.queue_numbers scoped to today only', () => {
    const sql = readMigration();

    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w-]+["']?\s+ON\s+public\.queue_numbers[\s\S]*?FOR\s+SELECT[\s\S]*?TO\s+anon[\s\S]*?USING\s*\(\s*queue_date\s*=\s*CURRENT_DATE\s*\)/i
    );
  });
});

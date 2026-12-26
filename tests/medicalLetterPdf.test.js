import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { generateLetterNumber } from '../src/lib/utils/medicalLetterPdf.js';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationPath = join(__dirname, '..', 'supabase', 'migrations', '024_medical_letters_and_referrals.sql');

function readMigration() {
  return readFileSync(migrationPath, 'utf8');
}

describe('generateLetterNumber', () => {
  const fixedDate = new Date('2026-12-15T10:00:00Z');

  it('generates SKD prefix for sehat letter type', () => {
    assert.equal(generateLetterNumber('sehat', 1, fixedDate), 'SKD/2026/12/001');
  });

  it('generates SKS prefix for sakit letter type', () => {
    assert.equal(generateLetterNumber('sakit', 1, fixedDate), 'SKS/2026/12/001');
  });

  it('generates SKM prefix for kematian letter type', () => {
    assert.equal(generateLetterNumber('kematian', 1, fixedDate), 'SKM/2026/12/001');
  });

  it('generates RUJ prefix for rujukan letter type', () => {
    assert.equal(generateLetterNumber('rujukan', 1, fixedDate), 'RUJ/2026/12/001');
  });

  it('zero-pads sequence number to 3 digits and month to 2 digits', () => {
    const janDate = new Date('2026-01-05T08:00:00Z');
    assert.equal(generateLetterNumber('sehat', 12, janDate), 'SKD/2026/01/012');
    assert.equal(generateLetterNumber('rujukan', 125, janDate), 'RUJ/2026/01/125');
  });
});

describe('024_medical_letters_and_referrals.sql migration', () => {
  it('creates public.medical_letters table with required columns and constraints', () => {
    const sql = readMigration();

    assert.match(sql, /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+public\.medical_letters/i);
    assert.match(sql, /\bid\b/i);
    assert.match(sql, /puskesmas_id\s+TEXT\s+NOT\s+NULL\s+REFERENCES\s+public\.puskesmas\s*\(\s*puskesmas_id\s*\)/i);
    assert.match(sql, /\bpatient_id\b/i);
    assert.match(sql, /\bvisit_id\b/i);
    assert.match(sql, /\bletter_number\b/i);
    assert.match(
      sql,
      /letter_type[\s\S]*?CHECK\s*\(\s*letter_type\s+IN\s*\(\s*'sehat'\s*,\s*'sakit'\s*,\s*'kematian'\s*,\s*'rujukan'\s*\)\s*\)/i
    );
  });

  it('enables RLS and defines multi-tenant policies', () => {
    const sql = readMigration();

    assert.match(sql, /ALTER\s+TABLE\s+public\.medical_letters\s+ENABLE\s+ROW\s+LEVEL\s+SECURITY/i);
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.medical_letters[\s\S]*?FOR\s+SELECT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
    assert.match(
      sql,
      /CREATE\s+POLICY\s+["']?[\w\s-]+["']?\s+ON\s+public\.medical_letters[\s\S]*?FOR\s+INSERT[\s\S]*?is_super_admin\s*\(\s*\)[\s\S]*?get_user_puskesmas_id\s*\(\s*\)/i
    );
  });
});

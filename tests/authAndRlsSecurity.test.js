import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const rootDir = join(__dirname, '..');
const authPath = join(rootDir, 'src', 'lib', 'auth.js');
const rlsMigrationPath = join(rootDir, 'supabase', 'migrations', '022_rbac_clinical_privacy_rls.sql');

function getCurrentUserBlock(source) {
  const start = source.indexOf('export async function getCurrentUser()');
  assert.notEqual(start, -1, 'getCurrentUser function must exist in src/lib/auth.js');
  const nextExport = source.indexOf('export ', start + 1);
  return nextExport === -1 ? source.slice(start) : source.slice(start, nextExport);
}

describe('src/lib/auth.js fail-closed authentication', () => {
  it('does NOT contain a synthetic fallback assigning role: admin or puskesmas_id: PKM-DEFAULT', () => {
    const source = readFileSync(authPath, 'utf8');
    const fnBody = getCurrentUserBlock(source);

    assert.doesNotMatch(fnBody, /role\s*:\s*['"]admin['"]/);
    assert.doesNotMatch(fnBody, /puskesmas_id\s*:\s*['"]PKM-DEFAULT['"]/);
    assert.doesNotMatch(fnBody, /\.upsert\s*\(/);
  });

  it('returns null when profile query returns an error or null while preserving profilePersisted on valid profiles', () => {
    const source = readFileSync(authPath, 'utf8');
    const fnBody = getCurrentUserBlock(source);

    assert.match(fnBody, /from\s*\(\s*['"]profiles['"]\s*\)/);
    assert.match(fnBody, /error\s*:\s*profileError/);
    assert.match(fnBody, /if\s*\(\s*profileError\s*\|\|\s*!profile\s*\)\s*\{[\s\S]*?return\s+null\s*;/);
    assert.match(fnBody, /profile\.profilePersisted\s*=\s*true/);
  });
});

describe('022_rbac_clinical_privacy_rls.sql clinical privacy RLS', () => {
  const clinicalTables = [
    { table: 'assessments', policy: 'assessments_select' },
    { table: 'cppt', policy: 'cppt_select' },
    { table: 'patient_diagnoses', policy: 'patient_diagnoses_select' },
    { table: 'lab_analysis', policy: 'lab_analysis_select' }
  ];

  const allowedClinicalRoles = [
    'admin',
    'dokter',
    'perawat',
    'bidan',
    'apoteker',
    'lab_teknis',
    'radiologi'
  ];

  it('migration file exists', () => {
    assert.equal(existsSync(rlsMigrationPath), true, '022_rbac_clinical_privacy_rls.sql must exist');
  });

  it('drops and recreates SELECT policies on all 4 clinical tables with role restriction and tenant isolation', () => {
    const sql = readFileSync(rlsMigrationPath, 'utf8');

    for (const { table, policy } of clinicalTables) {
      const dropRegex = new RegExp(
        `DROP\\s+POLICY\\s+IF\\s+EXISTS\\s+["']?${policy}["']?\\s+ON\\s+public\\.${table}\\s*;`,
        'i'
      );
      assert.match(sql, dropRegex, `Missing DROP POLICY IF EXISTS "${policy}" ON public.${table}`);

      const createRegex = new RegExp(
        `CREATE\\s+POLICY\\s+["']?${policy}["']?\\s+ON\\s+public\\.${table}\\s+FOR\\s+SELECT\\s+USING\\s*\\(([\\s\\S]*?)\\)\\s*;`,
        'i'
      );
      const match = sql.match(createRegex);
      assert.ok(match, `Missing CREATE POLICY "${policy}" ON public.${table} FOR SELECT USING (...)`);

      const usingClause = match[1];
      assert.match(
        usingClause,
        /public\.is_super_admin\(\)/i,
        `${table} SELECT policy must allow public.is_super_admin()`
      );
      assert.match(
        usingClause,
        /puskesmas_id\s*=\s*public\.get_user_puskesmas_id\(\)/i,
        `${table} SELECT policy must enforce puskesmas_id = public.get_user_puskesmas_id()`
      );
      assert.match(
        usingClause,
        /public\.get_user_role\(\)\s+IN\s*\(/i,
        `${table} SELECT policy must restrict roles using public.get_user_role() IN (...)`
      );

      for (const role of allowedClinicalRoles) {
        assert.match(
          usingClause,
          new RegExp(`'${role}'`, 'i'),
          `${table} SELECT policy must allow role '${role}'`
        );
      }

      assert.doesNotMatch(
        usingClause,
        /'kasir'/i,
        `${table} SELECT policy must NOT allow role 'kasir'`
      );
      assert.doesNotMatch(
        usingClause,
        /'registrasi'/i,
        `${table} SELECT policy must NOT allow role 'registrasi'`
      );
    }
  });
});

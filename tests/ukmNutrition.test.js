import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { calculateBmiAndNutritionStatus } from '../src/lib/utils/ukmNutrition.js';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationPath = join(__dirname, '..', 'supabase', 'migrations', '025_ukm_modules.sql');

describe('calculateBmiAndNutritionStatus', () => {
  it('classifies Gizi Kurang, Gizi Baik, Gizi Lebih, and Obesitas accurately', () => {
    const kurang = calculateBmiAndNutritionStatus(45, 170, 240);
    assert.equal(kurang.valid, true);
    assert.equal(kurang.bmi, 15.57);
    assert.equal(kurang.status, 'Gizi Kurang');

    const baik = calculateBmiAndNutritionStatus(60, 165, 300);
    assert.equal(baik.valid, true);
    assert.equal(baik.bmi, 22.04);
    assert.equal(baik.status, 'Gizi Baik');

    const lebih = calculateBmiAndNutritionStatus(75, 165, 300);
    assert.equal(lebih.valid, true);
    assert.equal(lebih.bmi, 27.55);
    assert.equal(lebih.status, 'Gizi Lebih');

    const obesitas = calculateBmiAndNutritionStatus(95, 165, 300);
    assert.equal(obesitas.valid, true);
    assert.equal(obesitas.bmi, 34.89);
    assert.equal(obesitas.status, 'Obesitas');
  });

  it('safely rejects invalid inputs (0, negative, null, undefined, NaN) without returning NaN or Infinity', () => {
    const invalidCases = [
      [0, 160, 24],
      [-5, 160, 24],
      [50, 0, 24],
      [50, -100, 24],
      [null, 160, 24],
      [50, null, 24],
      [undefined, 160, 24],
      [NaN, 160, 24],
      [50, NaN, 24],
      [Infinity, 160, 24],
      [50, 160, -1],
      ['abc', 160, 24]
    ];

    for (const [w, h, age] of invalidCases) {
      const res = calculateBmiAndNutritionStatus(w, h, age);
      assert.equal(res.valid, false);
      assert.equal(res.bmi, null);
      assert.equal(res.status, 'Data tidak valid');
      assert.equal(Number.isNaN(res.bmi), false);
      assert.equal(res.bmi === Infinity || res.bmi === -Infinity, false);
    }
  });
});

describe('025_ukm_modules.sql migration', () => {
  it('defines all 4 UKM tables with multi-tenant puskesmas_id and RLS policies', () => {
    const sql = readFileSync(migrationPath, 'utf8');
    const tables = [
      'ukm_kia_anc',
      'ukm_immunizations',
      'ukm_nutrition_posyandu',
      'ukm_p2p_surveillance'
    ];

    for (const table of tables) {
      assert.match(sql, new RegExp(`CREATE\\s+TABLE\\s+IF\\s+NOT\\s+EXISTS\\s+public\\.${table}`, 'i'));
      assert.match(sql, new RegExp(`ALTER\\s+TABLE\\s+public\\.${table}\\s+ENABLE\\s+ROW\\s+LEVEL\\s+SECURITY`, 'i'));
      assert.match(
        sql,
        new RegExp(
          `CREATE\\s+POLICY\\s+["']?[\\w\\s-]+["']?\\s+ON\\s+public\\.${table}[\\s\\S]*?is_super_admin\\s*\\(\\s*\\)[\\s\\S]*?get_user_puskesmas_id\\s*\\(\\s*\\)`,
          'i'
        )
      );
    }

    const puskesmasRefs = sql.match(/puskesmas_id\s+TEXT\s+NOT\s+NULL\s+REFERENCES\s+public\.puskesmas\s*\(\s*puskesmas_id\s*\)/gi) || [];
    assert.ok(puskesmasRefs.length >= 4, `Expected at least 4 puskesmas_id FK definitions, found ${puskesmasRefs.length}`);
  });
});

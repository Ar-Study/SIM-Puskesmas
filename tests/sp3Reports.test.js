import test from 'node:test';
import assert from 'node:assert/strict';
import {
  LB1_AGE_GROUPS,
  getAgeGroupLB1,
  aggregateLB1,
  aggregateLB4,
  buildLB1Csv,
  buildLB4Csv
} from '../src/lib/utils/sp3Reports.js';

test('LB1_AGE_GROUPS contains the exact 12 Kemenkes age groups in order', () => {
  assert.deepEqual(LB1_AGE_GROUPS, [
    '0-7hr',
    '8-28hr',
    '1bl-<1th',
    '1-4th',
    '5-9th',
    '10-14th',
    '15-19th',
    '20-44th',
    '45-54th',
    '55-59th',
    '60-69th',
    '>=70th'
  ]);
});

test('getAgeGroupLB1 maps boundary ages to exact Kemenkes LB1 age groups', () => {
  const ref = '2026-04-15';

  assert.equal(getAgeGroupLB1('2026-04-12', ref), '0-7hr');    // 3 days
  assert.equal(getAgeGroupLB1('2026-04-01', ref), '8-28hr');   // 14 days
  assert.equal(getAgeGroupLB1('2025-10-15', ref), '1bl-<1th'); // 6 months
  assert.equal(getAgeGroupLB1('2023-04-15', ref), '1-4th');    // 3 years
  assert.equal(getAgeGroupLB1('2019-04-15', ref), '5-9th');    // 7 years
  assert.equal(getAgeGroupLB1('2014-04-15', ref), '10-14th');  // 12 years
  assert.equal(getAgeGroupLB1('2009-04-15', ref), '15-19th');  // 17 years
  assert.equal(getAgeGroupLB1('1996-04-15', ref), '20-44th');  // 30 years
  assert.equal(getAgeGroupLB1('1976-04-15', ref), '45-54th');  // 50 years
  assert.equal(getAgeGroupLB1('1969-04-15', ref), '55-59th');  // 57 years
  assert.equal(getAgeGroupLB1('1961-04-15', ref), '60-69th');  // 65 years
  assert.equal(getAgeGroupLB1('1951-04-15', ref), '>=70th');   // 75 years
});

test('aggregateLB1 counts by ICD-10, 12 age groups, L/P, baru/lama, and total without double-counting', () => {
  const diagnosesRows = [
    {
      id: 'd1',
      diagnoses: { code: 'J06.9', name: 'Acute upper respiratory infection' },
      patient_visitations: {
        visit_date: '2026-04-15T08:00:00Z',
        is_new_case: true,
        patients: { date_of_birth: '1996-04-15', gender: 'L' }
      }
    },
    {
      id: 'd2',
      diagnoses: { code: 'J06.9', name: 'Acute upper respiratory infection' },
      patient_visitations: {
        visit_date: '2026-04-15T09:00:00Z',
        is_new_case: false,
        patients: { date_of_birth: '2023-04-15', gender: 'P' }
      }
    },
    {
      id: 'd3',
      diagnoses: { code: 'I10', name: 'Essential hypertension' },
      patient_visitations: {
        visit_date: '2026-04-15T10:00:00Z',
        case_type: 'lama',
        patients: { date_of_birth: '1951-04-15', gender: 'Laki-laki' }
      }
    }
  ];

  const rows = aggregateLB1(diagnosesRows);
  assert.equal(rows.length, 2);

  const ispa = rows.find((r) => r.code === 'J06.9');
  assert.ok(ispa);
  assert.equal(ispa.total, 2);
  assert.equal(ispa.L, 1);
  assert.equal(ispa.P, 1);
  assert.equal(ispa.baru, 1);
  assert.equal(ispa.lama, 1);
  assert.equal(ispa.ageGroups['20-44th'], 1);
  assert.equal(ispa.ageGroups['1-4th'], 1);
  const sumAgeGroups = Object.values(ispa.ageGroups).reduce((a, b) => a + b, 0);
  assert.equal(sumAgeGroups, ispa.total);

  const ht = rows.find((r) => r.code === 'I10');
  assert.ok(ht);
  assert.equal(ht.total, 1);
  assert.equal(ht.L, 1);
  assert.equal(ht.P, 0);
  assert.equal(ht.baru, 0);
  assert.equal(ht.lama, 1);
  assert.equal(ht.ageGroups['>=70th'], 1);
});

test('aggregateLB4 summarizes Rawat Jalan, IGD, Rawat Inap, Lab, Radiologi, and Rujukan counts', () => {
  const visits = [
    { visit_id: 'v1', visit_type: 'rawat_jalan', clinics: { name: 'Poli Umum' }, status_pulang: 'pulang' },
    { visit_id: 'v2', visit_type: 'rawat_jalan', clinics: { name: 'Poli Gigi' }, status_pulang: 'rujuk' },
    { visit_id: 'v3', visit_type: 'igd', clinics: { name: 'IGD' }, status_pulang: 'dirujuk' },
    { visit_id: 'v4', visit_type: 'rawat_inap', clinics: { name: 'Rawat Inap' } }
  ];
  const labOrders = [{ id: 'l1' }, { id: 'l2' }, { id: 'l3' }];
  const radOrders = [{ id: 'r1' }];
  const admissions = [
    { admission_id: 'a1', discharge_condition: 'sembuh' },
    { admission_id: 'a2', discharge_condition: 'rujuk' }
  ];
  const referralLetters = [{ id: 'ml1', letter_type: 'rujukan' }];

  const summary = aggregateLB4(visits, labOrders, radOrders, admissions, referralLetters);
  assert.equal(summary.rawatJalan, 2);
  assert.equal(summary.igd, 1);
  assert.equal(summary.rawatInap, 2);
  assert.equal(summary.lab, 3);
  assert.equal(summary.radiologi, 1);
  assert.equal(summary.rujukan, 4);
  assert.equal(summary.totalKunjungan, 4);
  assert.equal(summary.byClinic['Poli Umum'], 1);
  assert.equal(summary.byClinic['Poli Gigi'], 1);
});

test('buildLB1Csv and buildLB4Csv produce valid CSV strings with headers', () => {
  const lb1Rows = aggregateLB1([
    {
      diagnoses: { code: 'J06.9', name: 'ISPA, Akut' },
      patient_visitations: {
        visit_date: '2026-04-15',
        is_new_case: true,
        patients: { date_of_birth: '1996-04-15', gender: 'L' }
      }
    }
  ]);
  const lb1Csv = buildLB1Csv(lb1Rows);
  assert.match(lb1Csv, /Kode ICD-10/);
  assert.match(lb1Csv, /0-7hr/);
  assert.match(lb1Csv, />=70th/);
  assert.match(lb1Csv, /"ISPA, Akut"/);

  const lb4Summary = aggregateLB4(
    [{ visit_id: 'v1', visit_type: 'rawat_jalan', clinics: { name: 'Poli Umum' } }],
    [{ id: 'l1' }],
    [],
    []
  );
  const lb4Csv = buildLB4Csv(lb4Summary);
  assert.match(lb4Csv, /Kegiatan/);
  assert.match(lb4Csv, /Rawat Jalan/);
  assert.match(lb4Csv, /Laboratorium/);
});

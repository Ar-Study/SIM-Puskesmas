import test from 'node:test';
import assert from 'node:assert/strict';
import { calculateLplpoRows, buildLplpoCsv } from '../src/lib/utils/lplpoCalculator.js';

test('calculateLplpoRows computes LPLPO columns accurately for in-period logs', () => {
  const drugs = [
    { drug_id: 'd-1', name: 'Paracetamol 500mg', unit: 'tablet', stock: 80 },
    { drug_id: 'd-2', name: 'Amoxicillin 500mg', unit: 'kapsul', stock: 10 }
  ];
  const stockLogs = [
    { drug_id: 'd-1', change_type: 'in', quantity: 50, created_at: '2026-04-05T08:00:00.000Z' },
    { drug_id: 'd-1', change_type: 'out', quantity: 20, created_at: '2026-04-12T10:00:00.000Z' },
    { drug_id: 'd-2', change_type: 'out', quantity: 40, created_at: '2026-04-15T09:00:00.000Z' }
  ];

  const rows = calculateLplpoRows(drugs, stockLogs, '2026-04-01', '2026-04-30');
  assert.equal(rows.length, 2);

  const r1 = rows[0];
  assert.equal(r1.drug_id, 'd-1');
  assert.equal(r1.stok_awal, 50);
  assert.equal(r1.penerimaan, 50);
  assert.equal(r1.persediaan, r1.stok_awal + r1.penerimaan);
  assert.equal(r1.pemakaian, 20);
  assert.equal(r1.sisa_stok, r1.persediaan - r1.pemakaian);
  assert.equal(r1.stok_optimum, Math.ceil(20 * 1.5));
  assert.equal(r1.permintaan, Math.max(0, r1.stok_optimum - r1.sisa_stok));
  assert.equal(r1.permintaan, 0);

  const r2 = rows[1];
  assert.equal(r2.drug_id, 'd-2');
  assert.equal(r2.stok_awal, 50);
  assert.equal(r2.penerimaan, 0);
  assert.equal(r2.persediaan, 50);
  assert.equal(r2.pemakaian, 40);
  assert.equal(r2.sisa_stok, 10);
  assert.equal(r2.stok_optimum, 60);
  assert.equal(r2.permintaan, 50);
});

test('calculateLplpoRows handles empty logs, zero usage, and negative/out-of-period logs without NaN', () => {
  const drugs = [
    { drug_id: 'd-1', name: 'Vitamin C', unit: 'tablet', stock: 100 },
    { drug_id: 'd-2', name: 'Oralit', unit: 'sachet', stock: undefined }
  ];
  const stockLogs = [
    // Before period
    { drug_id: 'd-1', change_type: 'in', quantity: 30, created_at: '2026-03-15T08:00:00.000Z' },
    // After period
    { drug_id: 'd-1', change_type: 'out', quantity: 10, created_at: '2026-05-05T08:00:00.000Z' },
    // Negative and invalid quantities in period
    { drug_id: 'd-1', change_type: 'in', quantity: -5, created_at: '2026-04-10T08:00:00.000Z' },
    { drug_id: 'd-1', change_type: 'out', quantity: 'abc', created_at: '2026-04-11T08:00:00.000Z' }
  ];

  const rows = calculateLplpoRows(drugs, stockLogs, '2026-04-01', '2026-04-30');
  assert.equal(rows.length, 2);

  for (const row of rows) {
    assert.equal(Number.isNaN(row.stok_awal), false);
    assert.equal(Number.isNaN(row.penerimaan), false);
    assert.equal(Number.isNaN(row.persediaan), false);
    assert.equal(Number.isNaN(row.pemakaian), false);
    assert.equal(Number.isNaN(row.sisa_stok), false);
    assert.equal(Number.isNaN(row.stok_optimum), false);
    assert.equal(Number.isNaN(row.permintaan), false);
    assert.equal(row.persediaan, row.stok_awal + row.penerimaan);
    assert.equal(row.sisa_stok, row.persediaan - row.pemakaian);
    assert.equal(row.stok_optimum, Math.ceil(row.pemakaian * 1.5));
    assert.equal(row.permintaan, Math.max(0, row.stok_optimum - row.sisa_stok));
  }

  // d-1 had 10 deducted after periodEnd, so sisa_stok at periodEnd was 110
  assert.equal(rows[0].penerimaan, 0);
  assert.equal(rows[0].pemakaian, 0);
  assert.equal(rows[0].sisa_stok, 110);
  assert.equal(rows[0].stok_optimum, 0);
  assert.equal(rows[0].permintaan, 0);

  // d-2 had undefined stock and no logs
  assert.equal(rows[1].stok_awal, 0);
  assert.equal(rows[1].sisa_stok, 0);
});

test('buildLplpoCsv formats headers and escapes CSV values', () => {
  const rows = [
    {
      drug_id: 'd-1',
      name: 'Paracetamol, 500mg',
      unit: 'tablet',
      stok_awal: 50,
      penerimaan: 50,
      persediaan: 100,
      pemakaian: 20,
      sisa_stok: 80,
      stok_optimum: 30,
      permintaan: 0
    }
  ];
  const csv = buildLplpoCsv(rows);
  const lines = csv.trim().split('\n');
  assert.equal(lines.length, 2);
  assert.match(lines[0], /Nama Obat/);
  assert.match(lines[0], /Stok Optimum/);
  assert.match(lines[1], /"Paracetamol, 500mg"/);
});

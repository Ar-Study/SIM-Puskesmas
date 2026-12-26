function toTimestamp(value, endOfDay = false) {
  if (!value) return null;
  if (value instanceof Date) {
    const ms = value.getTime();
    return Number.isNaN(ms) ? null : ms;
  }
  const str = String(value).trim();
  if (!str) return null;
  const normalized = str.includes('T')
    ? str
    : `${str}${endOfDay ? 'T23:59:59.999Z' : 'T00:00:00.000Z'}`;
  const ms = Date.parse(normalized);
  return Number.isNaN(ms) ? null : ms;
}

function safeNonNegativeNumber(value) {
  const num = Number(value);
  if (!Number.isFinite(num) || num < 0) return 0;
  return num;
}

/**
 * Calculate LPLPO (Laporan Pemakaian dan Lembar Permintaan Obat) rows for a given period.
 *
 * @param {Array} drugs
 * @param {Array} stockLogs
 * @param {string|Date} periodStart
 * @param {string|Date} periodEnd
 * @returns {Array}
 */
export function calculateLplpoRows(drugs = [], stockLogs = [], periodStart, periodEnd) {
  const startMs = toTimestamp(periodStart, false);
  const endMs = toTimestamp(periodEnd, true);

  const logsByDrug = new Map();
  for (const log of stockLogs || []) {
    if (!log || !log.drug_id) continue;
    if (!logsByDrug.has(log.drug_id)) {
      logsByDrug.set(log.drug_id, []);
    }
    logsByDrug.get(log.drug_id).push(log);
  }

  return (drugs || []).map((drug) => {
    const currentStock = safeNonNegativeNumber(drug?.stock);
    const drugLogs = logsByDrug.get(drug?.drug_id) || [];

    let penerimaan = 0;
    let pemakaian = 0;
    let netAfterEnd = 0;

    for (const log of drugLogs) {
      const logMs = toTimestamp(log.created_at, false);
      if (logMs === null) continue;

      const qty = safeNonNegativeNumber(log.quantity);
      if (qty === 0) continue;

      const inPeriod =
        (startMs === null || logMs >= startMs) &&
        (endMs === null || logMs <= endMs);

      if (inPeriod) {
        if (log.change_type === 'in') {
          penerimaan += qty;
        } else if (log.change_type === 'out') {
          pemakaian += qty;
        }
      } else if (endMs !== null && logMs > endMs) {
        if (log.change_type === 'in') {
          netAfterEnd += qty;
        } else if (log.change_type === 'out') {
          netAfterEnd -= qty;
        }
      }
    }

    const sisaAtPeriodEnd = Math.max(0, currentStock - netAfterEnd);
    const stok_awal = Math.max(0, sisaAtPeriodEnd - penerimaan + pemakaian);
    const persediaan = stok_awal + penerimaan;
    const sisa_stok = persediaan - pemakaian;
    const stok_optimum = Math.ceil(pemakaian * 1.5);
    const permintaan = Math.max(0, stok_optimum - sisa_stok);

    return {
      drug_id: drug?.drug_id ?? '',
      name: drug?.name ?? '-',
      unit: drug?.unit ?? '-',
      funding_source: drug?.funding_source ?? 'BLUD',
      stok_awal,
      penerimaan,
      persediaan,
      pemakaian,
      sisa_stok,
      stok_optimum,
      permintaan
    };
  });
}

function escapeCsvCell(value) {
  const str = String(value ?? '');
  if (/[",\r\n]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

/**
 * Build CSV string from calculated LPLPO rows.
 *
 * @param {Array} rows
 * @returns {string}
 */
export function buildLplpoCsv(rows = []) {
  const headers = [
    'No',
    'Nama Obat',
    'Satuan',
    'Sumber',
    'Stok Awal',
    'Penerimaan',
    'Persediaan',
    'Pemakaian',
    'Sisa Stok',
    'Stok Optimum',
    'Permintaan'
  ];

  const lines = [headers.map(escapeCsvCell).join(',')];

  (rows || []).forEach((row, idx) => {
    const cells = [
      idx + 1,
      row.name ?? '-',
      row.unit ?? '-',
      row.funding_source ?? 'BLUD',
      row.stok_awal ?? 0,
      row.penerimaan ?? 0,
      row.persediaan ?? 0,
      row.pemakaian ?? 0,
      row.sisa_stok ?? 0,
      row.stok_optimum ?? 0,
      row.permintaan ?? 0
    ];
    lines.push(cells.map(escapeCsvCell).join(','));
  });

  return lines.join('\n');
}

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function formatLabelDate(dateValue) {
  const d = dateValue ? new Date(dateValue) : new Date();
  if (Number.isNaN(d.getTime())) return '-';
  return d.toLocaleDateString('id-ID', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric'
  });
}

/**
 * Build printable 60x40mm drug label (Etiket Obat) HTML document.
 *
 * @param {object} prescription
 * @param {Array} items
 * @param {object} [puskesmas]
 * @returns {string}
 */
export function buildDrugLabelHtml(prescription = {}, items = [], puskesmas = {}) {
  const facilityName = escapeHtml(puskesmas?.name || 'UPTD PUSKESMAS SMARTHEALTH');
  const facilitySub = escapeHtml(puskesmas?.address || 'Instalasi Farmasi');
  const patientName = escapeHtml(
    prescription?.patient_visitations?.patients?.full_name || prescription?.patient_name || '-'
  );
  const noRm = escapeHtml(
    prescription?.patient_visitations?.patients?.no_rm || prescription?.no_rm || '-'
  );
  const dateStr = escapeHtml(formatLabelDate(prescription?.dispensed_at || prescription?.created_at));

  const labelCards = (items || [])
    .map((item) => {
      const drugName = escapeHtml(item?.drugs?.name || item?.drug_name || '-');
      const qty = escapeHtml(item?.quantity ?? '');
      const unit = escapeHtml(item?.drugs?.unit || item?.unit || 'tablet');
      const dosage = escapeHtml(item?.dosage || '-');
      const frequency = escapeHtml(item?.frequency || '-');
      const duration = escapeHtml(item?.duration || '-');

      return `
        <div class="etiket">
          <div class="etiket-header">
            <div class="facility-name">${facilityName}</div>
            <div class="facility-sub">${facilitySub}</div>
          </div>
          <div class="meta-row">
            <span>Tgl: ${dateStr}</span>
            <span>RM: ${noRm}</span>
          </div>
          <div class="patient-name">${patientName}</div>
          <div class="drug-box">
            <div class="drug-name">${drugName}</div>
            <div class="drug-qty">${qty} ${unit}</div>
          </div>
          <div class="sig-grid">
            <div><strong>Dosis:</strong> ${dosage}</div>
            <div><strong>Aturan:</strong> ${frequency}</div>
            <div><strong>Durasi:</strong> ${duration}</div>
          </div>
          <div class="etiket-footer">Semoga Lekas Sembuh • Simpan di tempat sejuk &amp; kering</div>
        </div>
      `;
    })
    .join('\n');

  return `<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8" />
  <title>Etiket Obat - ${patientName}</title>
  <style>
    @page {
      size: 60mm 40mm;
      margin: 0;
    }
    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }
    body {
      font-family: Arial, Helvetica, sans-serif;
      color: #111827;
      background: #f3f4f6;
      padding: 8px;
    }
    .etiket {
      width: 60mm;
      height: 40mm;
      background: #ffffff;
      border: 1px solid #374151;
      padding: 2.2mm 2.5mm;
      margin-bottom: 4mm;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      page-break-after: always;
      break-after: page;
    }
    .etiket:last-child {
      page-break-after: auto;
      break-after: auto;
    }
    .etiket-header {
      text-align: center;
      border-bottom: 1px solid #111827;
      padding-bottom: 1mm;
    }
    .facility-name {
      font-size: 7.5pt;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.2px;
    }
    .facility-sub {
      font-size: 6pt;
      color: #4b5563;
    }
    .meta-row {
      display: flex;
      justify-content: space-between;
      font-size: 6.5pt;
      color: #374151;
      margin-top: 0.8mm;
    }
    .patient-name {
      font-size: 8pt;
      font-weight: 700;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .drug-box {
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      border-top: 1px dashed #9ca3af;
      border-bottom: 1px dashed #9ca3af;
      padding: 1mm 0;
      gap: 2mm;
    }
    .drug-name {
      font-size: 8pt;
      font-weight: 700;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .drug-qty {
      font-size: 7pt;
      font-weight: 600;
      white-space: nowrap;
    }
    .sig-grid {
      font-size: 6.8pt;
      line-height: 1.25;
    }
    .etiket-footer {
      font-size: 5.5pt;
      text-align: center;
      color: #4b5563;
      border-top: 0.5px solid #d1d5db;
      padding-top: 0.6mm;
    }
    @media print {
      body {
        background: #ffffff;
        padding: 0;
      }
      .etiket {
        border: none;
        margin: 0;
      }
    }
  </style>
</head>
<body>
  ${labelCards || '<p>Tidak ada item obat untuk dicetak.</p>'}
</body>
</html>`;
}

/**
 * Open a print window with 60x40mm drug labels (Etiket Obat).
 *
 * @param {object} prescription
 * @param {Array} items
 * @param {object} [puskesmas]
 */
export function printDrugLabels(prescription, items, puskesmas = {}) {
  if (typeof window === 'undefined') return;
  const html = buildDrugLabelHtml(prescription, items, puskesmas);
  const win = window.open('', '_blank', 'width=420,height=600');
  if (!win) {
    alert('Popup diblokir oleh browser. Izinkan popup untuk mencetak etiket obat.');
    return;
  }
  win.document.open();
  win.document.write(html);
  win.document.close();
  win.focus();
  setTimeout(() => {
    win.print();
  }, 250);
}

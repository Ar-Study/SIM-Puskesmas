import { formatCurrency, formatDateTime } from './helpers.js';

const PAYMENT_METHOD_LABELS = {
  cash: 'Tunai',
  card: 'Kartu',
  transfer: 'Transfer',
  bpjs: 'BPJS'
};

/**
 * Escape HTML special characters to prevent XSS in generated print markup.
 * @param {unknown} value
 * @returns {string}
 */
export function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/**
 * Build standalone HTML document for a cashier receipt (thermal / A5 friendly).
 * @param {object} invoice
 * @param {object} visit
 * @param {Array<{name?: string, category?: string, quantity?: number, unitPrice?: number, total?: number}>} items
 * @param {{name?: string, address?: string, phone?: string}} [puskesmas]
 * @returns {string}
 */
export function buildReceiptHtml(invoice = {}, visit = {}, items = [], puskesmas = {}) {
  const facilityName = escapeHtml(puskesmas?.name || 'UPT Puskesmas');
  const facilityAddress = escapeHtml(puskesmas?.address || '');
  const facilityPhone = escapeHtml(puskesmas?.phone || '');

  const invoiceNo = escapeHtml(invoice?.invoice_id || '-');
  const visitId = escapeHtml(visit?.visit_id || '-');
  const patientName = escapeHtml(visit?.patients?.full_name || '-');
  const noRm = escapeHtml(visit?.patients?.no_rm || '-');
  const clinicName = escapeHtml(visit?.clinics?.name || '-');
  const doctorName = escapeHtml(visit?.employees?.full_name || '-');
  const paidDate = escapeHtml(formatDateTime(invoice?.paid_at || visit?.visit_date));

  const methodKey = String(invoice?.payment_method || 'cash').toLowerCase();
  const paymentLabel = escapeHtml(PAYMENT_METHOD_LABELS[methodKey] || invoice?.payment_method || '-');
  const paymentNote = escapeHtml(invoice?.payment_note || '');

  const subtotal = Number(invoice?.total_amount ?? 0);
  const discount = Number(invoice?.discount ?? 0);
  const netAmount = Number(invoice?.net_amount ?? Math.max(0, subtotal - discount));
  const paidAmount = Number(invoice?.paid_amount ?? netAmount);

  const rowsHtml = (items || []).length > 0
    ? (items || [])
        .map((item) => {
          const name = escapeHtml(item?.name || '-');
          const category = item?.category ? `<div class="item-cat">${escapeHtml(item.category)}</div>` : '';
          const qty = Number(item?.quantity ?? 1);
          const unitPrice = escapeHtml(formatCurrency(item?.unitPrice ?? 0));
          const total = escapeHtml(formatCurrency(item?.total ?? 0));
          return `
            <tr>
              <td>
                <div class="item-name">${name}</div>
                ${category}
              </td>
              <td class="num">${qty}</td>
              <td class="num">${unitPrice}</td>
              <td class="num">${total}</td>
            </tr>
          `;
        })
        .join('')
    : `
        <tr>
          <td colspan="4" class="empty">Tidak ada rincian item</td>
        </tr>
      `;

  return `<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8" />
  <title>Kwitansi ${invoiceNo}</title>
  <style>
    @page { size: A5 portrait; margin: 10mm; }
    * { box-sizing: border-box; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      color: #111827;
      margin: 0;
      padding: 16px;
      font-size: 12px;
      line-height: 1.4;
    }
    .receipt { max-width: 560px; margin: 0 auto; }
    .header { text-align: center; border-bottom: 2px solid #111827; padding-bottom: 10px; margin-bottom: 12px; }
    .header h1 { margin: 0; font-size: 16px; text-transform: uppercase; letter-spacing: 0.5px; }
    .header p { margin: 2px 0 0; font-size: 11px; color: #4b5563; }
    .title { text-align: center; font-weight: 700; font-size: 14px; margin: 10px 0; letter-spacing: 1px; }
    .meta { width: 100%; border-collapse: collapse; margin-bottom: 12px; }
    .meta td { padding: 2px 4px; vertical-align: top; }
    .meta .label { color: #4b5563; width: 120px; }
    .items { width: 100%; border-collapse: collapse; margin-bottom: 12px; }
    .items th, .items td { border-bottom: 1px solid #e5e7eb; padding: 6px 4px; text-align: left; }
    .items th { background: #f3f4f6; font-size: 11px; text-transform: uppercase; }
    .items .num { text-align: right; white-space: nowrap; }
    .items .empty { text-align: center; color: #6b7280; padding: 12px; }
    .item-name { font-weight: 500; }
    .item-cat { font-size: 10px; color: #6b7280; }
    .totals { width: 100%; border-collapse: collapse; margin-top: 8px; }
    .totals td { padding: 3px 4px; }
    .totals .num { text-align: right; white-space: nowrap; }
    .totals .grand td { border-top: 2px solid #111827; font-weight: 700; font-size: 13px; padding-top: 6px; }
    .footer { margin-top: 18px; border-top: 1px dashed #9ca3af; padding-top: 10px; text-align: center; font-size: 11px; color: #4b5563; }
    @media print {
      body { padding: 0; }
    }
  </style>
</head>
<body>
  <div class="receipt">
    <div class="header">
      <h1>${facilityName}</h1>
      ${facilityAddress ? `<p>${facilityAddress}</p>` : ''}
      ${facilityPhone ? `<p>Telp: ${facilityPhone}</p>` : ''}
    </div>

    <div class="title">KWITANSI PEMBAYARAN</div>

    <table class="meta">
      <tr>
        <td class="label">No. Kwitansi</td>
        <td>: <strong>${invoiceNo}</strong></td>
        <td class="label">Tanggal</td>
        <td>: ${paidDate}</td>
      </tr>
      <tr>
        <td class="label">Nama Pasien</td>
        <td>: ${patientName}</td>
        <td class="label">No. RM</td>
        <td>: ${noRm}</td>
      </tr>
      <tr>
        <td class="label">ID Kunjungan</td>
        <td>: ${visitId}</td>
        <td class="label">Poli</td>
        <td>: ${clinicName}</td>
      </tr>
      <tr>
        <td class="label">Dokter</td>
        <td>: ${doctorName}</td>
        <td class="label">Metode Bayar</td>
        <td>: ${paymentLabel}</td>
      </tr>
      ${paymentNote ? `<tr><td class="label">Catatan</td><td colspan="3">: ${paymentNote}</td></tr>` : ''}
    </table>

    <table class="items">
      <thead>
        <tr>
          <th>Layanan / Item</th>
          <th class="num">Qty</th>
          <th class="num">Harga</th>
          <th class="num">Subtotal</th>
        </tr>
      </thead>
      <tbody>
        ${rowsHtml}
      </tbody>
    </table>

    <table class="totals">
      <tr>
        <td>Subtotal</td>
        <td class="num">${escapeHtml(formatCurrency(subtotal))}</td>
      </tr>
      <tr>
        <td>Diskon</td>
        <td class="num">${escapeHtml(formatCurrency(discount))}</td>
      </tr>
      <tr class="grand">
        <td>Total Bayar</td>
        <td class="num">${escapeHtml(formatCurrency(netAmount))}</td>
      </tr>
      <tr>
        <td>Dibayar (${paymentLabel})</td>
        <td class="num">${escapeHtml(formatCurrency(paidAmount))}</td>
      </tr>
    </table>

    <div class="footer">
      <p>Terima kasih atas kunjungan Anda. Semoga lekas sembuh.</p>
    </div>
  </div>
</body>
</html>`;
}

/**
 * Open a print window with the formatted receipt HTML, falling back to window.print() if blocked.
 * @param {object} invoice
 * @param {object} visit
 * @param {Array} items
 * @param {object} [puskesmas]
 */
export function printReceipt(invoice, visit, items = [], puskesmas = {}) {
  const html = buildReceiptHtml(invoice, visit, items, puskesmas);
  const printWin = window.open('', '_blank', 'width=720,height=900');

  if (!printWin) {
    window.print();
    return;
  }

  printWin.document.open();
  printWin.document.write(html);
  printWin.document.close();
  printWin.focus();
  printWin.onafterprint = () => {
    printWin.close();
  };
  printWin.print();
}

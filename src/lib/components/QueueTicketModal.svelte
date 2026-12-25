<script module>
  function escapeHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatDateTime(queueDate) {
    const now = new Date();
    const timeStr = now.toLocaleTimeString('id-ID', {
      hour: '2-digit',
      minute: '2-digit'
    });
    if (!queueDate) {
      const dateStr = now.toLocaleDateString('id-ID', {
        day: '2-digit',
        month: 'long',
        year: 'numeric'
      });
      return `${dateStr}, ${timeStr}`;
    }
    const parsed = new Date(`${queueDate}T00:00:00`);
    if (Number.isNaN(parsed.getTime())) {
      return `${queueDate}, ${timeStr}`;
    }
    const dateStr = parsed.toLocaleDateString('id-ID', {
      day: '2-digit',
      month: 'long',
      year: 'numeric'
    });
    return `${dateStr}, ${timeStr}`;
  }

  /**
   * Open a thermal-friendly 80mm print window for a queue ticket.
   * @param {{
   *   queue_number: string,
   *   patient_name?: string,
   *   no_rm?: string,
   *   clinic_name?: string,
   *   queue_date?: string,
   *   puskesmas_name?: string,
   *   visit_id?: string
   * }} ticket
   */
  export function printQueueTicket(ticket) {
    if (!ticket || typeof window === 'undefined') return;

    const headerTitle = escapeHtml(ticket.puskesmas_name || 'SMARTHEALTH PUSKESMAS');
    const queueNumber = escapeHtml(ticket.queue_number || '-');
    const patientName = escapeHtml(ticket.patient_name || '-');
    const noRm = escapeHtml(ticket.no_rm || '-');
    const clinicName = escapeHtml(ticket.clinic_name || '-');
    const dateTime = escapeHtml(formatDateTime(ticket.queue_date));
    const visitIdRow = ticket.visit_id
      ? `<div class="row"><span class="label">ID Kunjungan</span><span class="value">${escapeHtml(ticket.visit_id)}</span></div>`
      : '';

    const html = `<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <title>Struk Antrian ${queueNumber}</title>
  <style>
    @page {
      size: 80mm auto;
      margin: 4mm;
    }
    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }
    body {
      width: 72mm;
      margin: 0 auto;
      font-family: 'Courier New', Courier, monospace;
      color: #111827;
      font-size: 12px;
      line-height: 1.4;
      padding: 6px 2px;
    }
    .center {
      text-align: center;
    }
    .header {
      font-size: 14px;
      font-weight: 700;
      letter-spacing: 0.5px;
      text-transform: uppercase;
    }
    .subtitle {
      font-size: 11px;
      color: #4b5563;
      margin-top: 2px;
    }
    .divider {
      border-top: 1px dashed #9ca3af;
      margin: 10px 0;
    }
    .queue-label {
      font-size: 11px;
      text-transform: uppercase;
      letter-spacing: 1px;
      color: #374151;
    }
    .queue-number {
      font-size: 32px;
      font-weight: 900;
      letter-spacing: 2px;
      margin: 6px 0;
    }
    .clinic-badge {
      font-size: 13px;
      font-weight: 700;
      margin-top: 2px;
    }
    .details {
      display: flex;
      flex-direction: column;
      gap: 4px;
    }
    .row {
      display: flex;
      justify-content: space-between;
      gap: 8px;
    }
    .label {
      color: #4b5563;
      flex-shrink: 0;
    }
    .value {
      font-weight: 700;
      text-align: right;
      word-break: break-word;
    }
    .footer {
      font-size: 11px;
      color: #4b5563;
      margin-top: 6px;
    }
  </style>
</head>
<body>
  <div class="center">
    <div class="header">${headerTitle}</div>
    <div class="subtitle">Nomor Antrian Pelayanan</div>
  </div>
  <div class="divider"></div>
  <div class="center">
    <div class="queue-label">Nomor Antrian</div>
    <div class="queue-number">${queueNumber}</div>
    <div class="clinic-badge">${clinicName}</div>
  </div>
  <div class="divider"></div>
  <div class="details">
    <div class="row"><span class="label">Nama Pasien</span><span class="value">${patientName}</span></div>
    <div class="row"><span class="label">No. RM</span><span class="value">${noRm}</span></div>
    ${visitIdRow}
    <div class="row"><span class="label">Tanggal/Jam</span><span class="value">${dateTime}</span></div>
  </div>
  <div class="divider"></div>
  <div class="center footer">
    Silakan menunggu di ruang tunggu.<br />
    Terima kasih atas kunjungan Anda.
  </div>
</body>
</html>`;

    const printWindow = window.open('', '_blank', 'width=360,height=600');
    if (!printWindow) {
      window.print();
      return;
    }

    printWindow.document.open();
    printWindow.document.write(html);
    printWindow.document.close();
    printWindow.focus();
    setTimeout(() => {
      printWindow.print();
      printWindow.close();
    }, 200);
  }
</script>

<script>
  let {
    ticket = null,
    onClose = () => {},
    continueLabel = 'Lanjut ke Daftar Registrasi'
  } = $props();

  const formattedDateTime = $derived(ticket ? formatDateTime(ticket.queue_date) : '');
</script>

{#if ticket}
  <div
    class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 backdrop-blur-sm p-4"
    role="dialog"
    aria-modal="true"
    aria-labelledby="queue-ticket-title"
  >
    <div class="bg-white rounded-2xl shadow-2xl w-full max-w-md overflow-hidden border border-gray-100">
      <div class="bg-emerald-600 px-6 py-5 text-center text-white">
        <div class="w-12 h-12 mx-auto mb-3 rounded-full bg-white/20 flex items-center justify-center">
          <svg class="w-7 h-7 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75 11.25 15 15 9.75M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z" />
          </svg>
        </div>
        <h2 id="queue-ticket-title" class="text-xl font-bold">Registrasi Berhasil</h2>
        {#if ticket.puskesmas_name}
          <p class="text-sm text-emerald-100 mt-0.5">{ticket.puskesmas_name}</p>
        {/if}
      </div>

      <div class="p-6 space-y-5">
        <div class="text-center bg-emerald-50 border-2 border-emerald-200 rounded-2xl py-5 px-4">
          <p class="text-xs font-semibold uppercase tracking-widest text-emerald-700 mb-1">
            Nomor Antrian
          </p>
          <p class="text-4xl sm:text-5xl font-black font-mono tracking-wider text-emerald-800">
            {ticket.queue_number}
          </p>
          <p class="text-sm font-semibold text-emerald-700 mt-2">
            {ticket.clinic_name || '-'}
          </p>
        </div>

        <div class="bg-gray-50 rounded-xl p-4 space-y-2.5 text-sm border border-gray-100">
          <div class="flex items-center justify-between gap-4">
            <span class="text-gray-500">Nama Pasien</span>
            <span class="font-semibold text-gray-900 text-right">{ticket.patient_name || '-'}</span>
          </div>
          <div class="flex items-center justify-between gap-4">
            <span class="text-gray-500">No. RM</span>
            <span class="font-mono font-semibold text-gray-900">{ticket.no_rm || '-'}</span>
          </div>
          <div class="flex items-center justify-between gap-4">
            <span class="text-gray-500">Poli Tujuan</span>
            <span class="font-semibold text-gray-900 text-right">{ticket.clinic_name || '-'}</span>
          </div>
          <div class="flex items-center justify-between gap-4">
            <span class="text-gray-500">Tanggal / Waktu</span>
            <span class="font-medium text-gray-900 text-right">{formattedDateTime}</span>
          </div>
        </div>

        <div class="flex flex-col sm:flex-row gap-3 pt-1">
          <button
            type="button"
            onclick={() => printQueueTicket(ticket)}
            class="btn-primary flex-1 flex items-center justify-center gap-2"
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M6.72 13.829c-.24.03-.48.062-.72.096m.72-.096a42.415 42.415 0 0 1 10.56 0m-10.56 0L6.34 18m10.94-4.171c.24.03.48.062.72.096m-.72-.096L17.66 18m0 0 .229 2.523a1.125 1.125 0 0 1-1.12 1.227H7.231c-.662 0-1.18-.568-1.12-1.227L6.34 18m11.318 0h1.091A2.25 2.25 0 0 0 21 15.75V9.456c0-1.081-.768-2.015-1.837-2.175a48.055 48.055 0 0 0-1.913-.247M6.34 18H5.25A2.25 2.25 0 0 1 3 15.75V9.456c0-1.081.768-2.015 1.837-2.175a48.041 48.041 0 0 1 1.913-.247m10.5 0a48.536 48.536 0 0 0-10.5 0m10.5 0V3.375c0-.621-.504-1.125-1.125-1.125h-8.25c-.621 0-1.125.504-1.125 1.125v3.659M18 10.5h.008v.008H18V10.5Zm-3 0h.008v.008H15V10.5Z" />
            </svg>
            Cetak Struk
          </button>
          <button
            type="button"
            onclick={onClose}
            class="btn-secondary flex-1"
          >
            {continueLabel}
          </button>
        </div>
      </div>
    </div>
  </div>
{/if}

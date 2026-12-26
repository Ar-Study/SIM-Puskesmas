<script>
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, logAudit } from '$lib/auth';

  let {
    open = false,
    mode = 'informed',
    patient = null,
    visitId = null,
    puskesmasId = null,
    onSaved = () => {},
    onClose = () => {}
  } = $props();

  let consentType = $state('informed_accept');
  let procedureName = $state('');
  let signerName = $state('');
  let signerRelation = $state('Pasien Sendiri');
  let witnessName = $state('');
  let notes = $state('');
  let saving = $state(false);
  let errorMsg = $state('');
  let savedRecord = $state(null);

  const relationOptions = [
    'Pasien Sendiri',
    'Suami / Istri',
    'Orang Tua',
    'Anak',
    'Keluarga Lainnya',
    'Wali Sah'
  ];

  $effect(() => {
    if (open) {
      consentType = mode === 'general' ? 'general' : 'informed_accept';
      procedureName = '';
      signerName = patient?.full_name || '';
      signerRelation = 'Pasien Sendiri';
      witnessName = '';
      notes = '';
      errorMsg = '';
      savedRecord = null;
    }
  });

  function escapeHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatPrintDate(isoString) {
    const dt = isoString ? new Date(isoString) : new Date();
    return dt.toLocaleString('id-ID', {
      day: '2-digit',
      month: 'long',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit'
    });
  }

  function printConsentSheet() {
    if (typeof window === 'undefined') return;
    const isGeneral = mode === 'general' || consentType === 'general';
    const isRefuse = consentType === 'informed_refuse';
    const title = isGeneral
      ? 'LEMBAR PERSETUJUAN UMUM (GENERAL CONSENT)'
      : isRefuse
        ? 'LEMBAR PENOLAKAN TINDAKAN MEDIS (INFORMED REFUSAL)'
        : 'LEMBAR PERSETUJUAN TINDAKAN MEDIS (INFORMED CONSENT)';

    const statementText = isGeneral
      ? 'Dengan menandatangani formulir ini, saya menyatakan telah menerima penjelasan dan menyetujui ketentuan umum pelayanan kesehatan, hak dan kewajiban pasien, pelepasan informasi medis sesuai ketentuan Permenkes No. 24 Tahun 2022 tentang Rekam Medis, serta ketentuan pembiayaan di Puskesmas.'
      : isRefuse
        ? `Dengan menandatangani formulir ini, saya menyatakan telah menerima informasi lengkap mengenai tujuan, prosedur, manfaat, risiko, dan alternatif dari tindakan medis "${escapeHtml(procedureName || '-')}", dan dengan sadar menyatakan MENOLAK dilakukannya tindakan medis tersebut beserta segala konsekuensinya.`
        : `Dengan menandatangani formulir ini, saya menyatakan telah menerima informasi lengkap mengenai tujuan, prosedur, manfaat, risiko, dan alternatif dari tindakan medis "${escapeHtml(procedureName || '-')}", dan dengan sadar menyatakan MENYETUJUI dilakukannya tindakan medis tersebut.`;

    const signedAt = formatPrintDate(savedRecord?.signed_at);
    const html = `<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <title>${escapeHtml(title)}</title>
  <style>
    @page { size: A4; margin: 18mm; }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body { font-family: Arial, Helvetica, sans-serif; color: #111827; font-size: 12px; line-height: 1.5; }
    .header { text-align: center; border-bottom: 2px solid #111827; padding-bottom: 10px; margin-bottom: 16px; }
    .header h1 { font-size: 15px; font-weight: 700; letter-spacing: 0.4px; }
    .header p { font-size: 11px; color: #4b5563; margin-top: 2px; }
    .section { margin-bottom: 14px; }
    .section-title { font-size: 12px; font-weight: 700; background: #f3f4f6; padding: 6px 10px; border-left: 3px solid #059669; margin-bottom: 8px; }
    table { width: 100%; border-collapse: collapse; }
    td { padding: 4px 6px; vertical-align: top; }
    td.label { width: 32%; color: #4b5563; }
    td.val { font-weight: 600; }
    .statement { border: 1px solid #d1d5db; border-radius: 6px; padding: 12px; background: #fafafa; text-align: justify; }
    .signatures { display: flex; justify-content: space-between; margin-top: 36px; gap: 24px; }
    .sig-box { flex: 1; text-align: center; }
    .sig-line { margin-top: 56px; border-top: 1px solid #111827; padding-top: 4px; font-weight: 600; }
    .muted { font-size: 11px; color: #6b7280; }
  </style>
</head>
<body>
  <div class="header">
    <h1>${escapeHtml(title)}</h1>
    <p>Sesuai Permenkes No. 24 Tahun 2022 tentang Rekam Medis</p>
  </div>

  <div class="section">
    <div class="section-title">Identitas Pasien</div>
    <table>
      <tr><td class="label">Nama Pasien</td><td class="val">: ${escapeHtml(patient?.full_name || '-')}</td></tr>
      <tr><td class="label">No. Rekam Medis</td><td class="val">: ${escapeHtml(patient?.no_rm || '-')}</td></tr>
      <tr><td class="label">ID Kunjungan</td><td class="val">: ${escapeHtml(visitId || '-')}</td></tr>
      <tr><td class="label">Waktu Persetujuan</td><td class="val">: ${escapeHtml(signedAt)}</td></tr>
    </table>
  </div>

  <div class="section">
    <div class="section-title">Detail Persetujuan</div>
    <table>
      <tr><td class="label">Jenis Formulir</td><td class="val">: ${escapeHtml(isGeneral ? 'General Consent (Persetujuan Umum)' : isRefuse ? 'Informed Consent - Penolakan Tindakan' : 'Informed Consent - Persetujuan Tindakan')}</td></tr>
      ${!isGeneral ? `<tr><td class="label">Nama Tindakan Medis</td><td class="val">: ${escapeHtml(procedureName || '-')}</td></tr>` : ''}
      <tr><td class="label">Nama Penandatangan</td><td class="val">: ${escapeHtml(signerName || '-')}</td></tr>
      <tr><td class="label">Hubungan dengan Pasien</td><td class="val">: ${escapeHtml(signerRelation || '-')}</td></tr>
      <tr><td class="label">Saksi</td><td class="val">: ${escapeHtml(witnessName || '-')}</td></tr>
      ${notes ? `<tr><td class="label">Catatan Tambahan</td><td class="val">: ${escapeHtml(notes)}</td></tr>` : ''}
    </table>
  </div>

  <div class="section">
    <div class="section-title">Pernyataan</div>
    <div class="statement">${statementText}</div>
  </div>

  <div class="signatures">
    <div class="sig-box">
      <div class="muted">Yang Menyatakan (${escapeHtml(signerRelation || 'Pasien')})</div>
      <div class="sig-line">${escapeHtml(signerName || '........................')}</div>
    </div>
    <div class="sig-box">
      <div class="muted">Saksi / Petugas</div>
      <div class="sig-line">${escapeHtml(witnessName || '........................')}</div>
    </div>
  </div>
</body>
</html>`;

    const win = window.open('', '_blank', 'width=800,height=900');
    if (!win) return;
    win.document.open();
    win.document.write(html);
    win.document.close();
    win.focus();
    setTimeout(() => {
      win.print();
    }, 250);
  }

  async function handleSubmit(e) {
    e.preventDefault();
    errorMsg = '';

    if (!patient?.patient_id) {
      errorMsg = 'Data pasien tidak valid.';
      return;
    }
    if (mode !== 'general' && !procedureName.trim()) {
      errorMsg = 'Nama tindakan medis wajib diisi.';
      return;
    }
    if (!signerName.trim()) {
      errorMsg = 'Nama penandatangan wajib diisi.';
      return;
    }

    saving = true;
    try {
      const currentUser = await getCurrentUser();
      const profile = currentUser?.profile;
      const effectivePuskesmasId = puskesmasId || profile?.puskesmas_id || null;

      const payload = {
        patient_id: patient.patient_id,
        visit_id: visitId || null,
        consent_type: mode === 'general' ? 'general' : consentType,
        procedure_name: mode === 'general' ? null : procedureName.trim(),
        signer_name: signerName.trim(),
        signer_relation: signerRelation || 'Pasien Sendiri',
        witness_name: witnessName.trim() || null,
        notes: notes.trim() || null,
        signed_at: new Date().toISOString(),
        created_by: profile?.profilePersisted ? profile.id : null
      };

      if (effectivePuskesmasId) {
        payload.puskesmas_id = effectivePuskesmasId;
      }

      const { data, error } = await supabase
        .from('patient_consents')
        .insert(payload)
        .select()
        .single();

      if (error) throw error;

      savedRecord = data;
      await logAudit('CREATE', 'patient_consents', data.id, null, payload);
      onSaved(data);
    } catch (err) {
      console.error('Gagal menyimpan persetujuan:', err);
      errorMsg = err?.message || 'Gagal menyimpan data persetujuan.';
    } finally {
      saving = false;
    }
  }
</script>

{#if open}
  <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4">
    <div class="bg-white rounded-2xl shadow-xl w-full max-w-xl max-h-[90vh] overflow-y-auto">
      <div class="flex items-center justify-between px-6 py-4 border-b border-gray-200">
        <div>
          <h2 class="text-lg font-bold text-gray-900">
            {mode === 'general' ? 'Persetujuan Umum (General Consent)' : 'Informed Consent Tindakan Medis'}
          </h2>
          <p class="text-xs text-gray-500 mt-0.5">
            {patient?.full_name || '-'} &bull; RM: {patient?.no_rm || '-'}
          </p>
        </div>
        <button
          type="button"
          class="p-1.5 rounded-lg text-gray-400 hover:text-gray-600 hover:bg-gray-100"
          onclick={onClose}
          aria-label="Tutup"
        >
          <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M6 18L18 6M6 6l12 12" />
          </svg>
        </button>
      </div>

      <form onsubmit={handleSubmit} class="p-6 space-y-4">
        {#if mode !== 'general'}
          <div>
            <span class="label">Keputusan Pasien / Keluarga <span class="text-red-500">*</span></span>
            <div class="grid grid-cols-2 gap-3 mt-1">
              <label class="flex items-center gap-2 p-3 rounded-xl border cursor-pointer transition-colors {consentType === 'informed_accept' ? 'border-emerald-500 bg-emerald-50 text-emerald-800' : 'border-gray-200 hover:bg-gray-50'}">
                <input
                  type="radio"
                  name="consentType"
                  value="informed_accept"
                  bind:group={consentType}
                  class="text-emerald-600 focus:ring-emerald-500"
                />
                <span class="text-sm font-medium">Setuju Tindakan</span>
              </label>
              <label class="flex items-center gap-2 p-3 rounded-xl border cursor-pointer transition-colors {consentType === 'informed_refuse' ? 'border-red-500 bg-red-50 text-red-800' : 'border-gray-200 hover:bg-gray-50'}">
                <input
                  type="radio"
                  name="consentType"
                  value="informed_refuse"
                  bind:group={consentType}
                  class="text-red-600 focus:ring-red-500"
                />
                <span class="text-sm font-medium">Menolak Tindakan</span>
              </label>
            </div>
          </div>

          <div>
            <label for="consent-procedure" class="label">Nama Tindakan Medis <span class="text-red-500">*</span></label>
            <input
              id="consent-procedure"
              type="text"
              bind:value={procedureName}
              required
              class="input-field"
              placeholder="Contoh: Jahit Luka, Pemasangan Infus, Ekstraksi Gigi..."
            />
          </div>
        {:else}
          <div class="p-3 bg-emerald-50 border border-emerald-200 rounded-xl text-xs text-emerald-800 leading-relaxed">
            Pasien/wali menyetujui ketentuan umum pelayanan kesehatan, hak &amp; kewajiban pasien, serta pengelolaan rekam medis elektronik sesuai Permenkes No. 24 Tahun 2022.
          </div>
        {/if}

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label for="consent-signer" class="label">Nama Penandatangan <span class="text-red-500">*</span></label>
            <input
              id="consent-signer"
              type="text"
              bind:value={signerName}
              required
              class="input-field"
              placeholder="Nama lengkap penandatangan"
            />
          </div>

          <div>
            <label for="consent-relation" class="label">Hubungan dengan Pasien</label>
            <select id="consent-relation" bind:value={signerRelation} class="select-field">
              {#each relationOptions as opt}
                <option value={opt}>{opt}</option>
              {/each}
            </select>
          </div>
        </div>

        <div>
          <label for="consent-witness" class="label">Nama Saksi / Petugas</label>
          <input
            id="consent-witness"
            type="text"
            bind:value={witnessName}
            class="input-field"
            placeholder="Nama saksi atau petugas (opsional)"
          />
        </div>

        <div>
          <label for="consent-notes" class="label">Catatan Tambahan</label>
          <textarea
            id="consent-notes"
            bind:value={notes}
            rows="2"
            class="input-field"
            placeholder="Risiko yang dijelaskan, alasan penolakan, atau catatan lainnya..."
          ></textarea>
        </div>

        {#if errorMsg}
          <div class="p-3 bg-red-50 border border-red-200 rounded-xl text-sm text-red-700">
            {errorMsg}
          </div>
        {/if}

        {#if savedRecord}
          <div class="p-3 bg-emerald-50 border border-emerald-200 rounded-xl text-sm text-emerald-700">
            Persetujuan berhasil disimpan. Anda dapat mencetak lembar persetujuan atau menutup jendela ini.
          </div>
        {/if}

        <div class="flex flex-wrap items-center justify-between gap-2 pt-3 border-t border-gray-200">
          <button
            type="button"
            class="btn-secondary btn-sm flex items-center gap-1.5"
            onclick={printConsentSheet}
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M6.72 13.829c-.24.03-.48.062-.72.096m.72-.096a42.415 42.415 0 0 1 10.56 0m-10.56 0L6.34 18m10.94-4.171c.24.03.48.062.72.096m-.72-.096L17.66 18m0 0 .229 2.523a1.125 1.125 0 0 1-1.12 1.227H7.231c-.662 0-1.18-.568-1.12-1.227L6.34 18m11.318 0h1.091A2.25 2.25 0 0 0 21 15.75V9.456c0-1.081-.768-2.015-1.837-2.175a48.055 48.055 0 0 0-1.913-.247M6.34 18H5.25A2.25 2.25 0 0 1 3 15.75V9.456c0-1.081.768-2.015 1.837-2.175a48.041 48.041 0 0 1 1.913-.247m10.5 0a48.536 48.536 0 0 0-10.5 0m10.5 0V3.375c0-.621-.504-1.125-1.125-1.125h-8.25c-.621 0-1.125.504-1.125 1.125v3.659M18 10.5h.008v.008H18V10.5Zm-3 0h.008v.008H15V10.5Z" />
            </svg>
            Cetak Lembar Persetujuan
          </button>

          <div class="flex items-center gap-2">
            <button type="button" class="btn-secondary btn-sm" onclick={onClose}>
              {savedRecord ? 'Tutup' : 'Batal'}
            </button>
            {#if !savedRecord}
              <button type="submit" class="btn-primary btn-sm" disabled={saving}>
                {saving ? 'Menyimpan...' : 'Simpan Persetujuan'}
              </button>
            {/if}
          </div>
        </div>
      </form>
    </div>
  </div>
{/if}

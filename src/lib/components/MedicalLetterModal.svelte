<script>
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, logAudit } from '$lib/auth';
  import { generateLetterNumber, generateMedicalLetterPdf } from '$lib/utils/medicalLetterPdf';

  let {
    open = false,
    patient = null,
    visitId = null,
    admissionId = null,
    puskesmasId = null,
    defaultDiagnosis = '',
    onSaved = () => {},
    onClose = () => {}
  } = $props();

  let letterType = $state('sehat');
  let doctorName = $state('');
  let doctorSip = $state('');
  let purpose = $state('');
  let diagnosis = $state('');
  let restDays = $state(2);
  let restStartDate = $state('');
  let restEndDate = $state('');
  let referralDestination = $state('');
  let referralDepartment = $state('');
  let referralReason = $state('');
  let deathDatetime = $state('');
  let causeOfDeath = $state('');
  let notes = $state('');

  let saving = $state(false);
  let errorMsg = $state('');
  let savedLetter = $state(null);
  let puskesmasInfo = $state(null);

  const letterTypes = [
    { value: 'sehat', label: 'Surat Sehat (SKD)' },
    { value: 'sakit', label: 'Surat Sakit (SKS)' },
    { value: 'kematian', label: 'Surat Kematian (SKM)' },
    { value: 'rujukan', label: 'Surat Rujukan (RUJ)' }
  ];

  $effect(() => {
    if (open) {
      const today = new Date().toISOString().split('T')[0];
      letterType = 'sehat';
      purpose = '';
      diagnosis = defaultDiagnosis || '';
      restDays = 2;
      restStartDate = today;
      restEndDate = today;
      referralDestination = '';
      referralDepartment = '';
      referralReason = '';
      deathDatetime = new Date().toISOString().slice(0, 16);
      causeOfDeath = '';
      notes = '';
      errorMsg = '';
      savedLetter = null;
      loadInitialMeta();
    }
  });

  async function loadInitialMeta() {
    try {
      const current = await getCurrentUser();
      const profile = current?.profile;
      if (profile?.full_name && !doctorName) {
        doctorName = profile.full_name;
      }
      const effectivePuskId = puskesmasId || profile?.puskesmas_id;
      if (effectivePuskId) {
        const { data } = await supabase
          .from('puskesmas')
          .select('*')
          .eq('puskesmas_id', effectivePuskId)
          .maybeSingle();
        if (data) puskesmasInfo = data;
      }
    } catch (e) {
      console.error('Gagal memuat metadata surat:', e);
    }
  }

  function handleDownloadPdf(record = savedLetter) {
    if (!record) return;
    generateMedicalLetterPdf(
      record,
      patient || {},
      { full_name: record.doctor_name || doctorName, sip: record.doctor_sip || doctorSip },
      puskesmasInfo || {}
    );
  }

  async function handleSubmit(e) {
    e.preventDefault();
    errorMsg = '';

    if (!patient?.patient_id) {
      errorMsg = 'Data pasien tidak valid.';
      return;
    }
    if (letterType === 'rujukan' && !referralDestination.trim()) {
      errorMsg = 'Faskes / RS tujuan rujukan wajib diisi.';
      return;
    }
    if (letterType === 'kematian' && !causeOfDeath.trim()) {
      errorMsg = 'Penyebab kematian wajib diisi.';
      return;
    }

    saving = true;
    try {
      const current = await getCurrentUser();
      const profile = current?.profile;
      const effectivePuskesmasId = puskesmasId || profile?.puskesmas_id || null;

      // Determine next sequence for this letter type in current month
      const now = new Date();
      const monthStart = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)).toISOString();
      const { count } = await supabase
        .from('medical_letters')
        .select('id', { count: 'exact', head: true })
        .eq('letter_type', letterType)
        .gte('issued_at', monthStart);

      const seq = (count || 0) + 1;
      const letterNumber = generateLetterNumber(letterType, seq, now);

      const payload = {
        patient_id: patient.patient_id,
        visit_id: visitId || null,
        admission_id: admissionId || null,
        letter_type: letterType,
        letter_number: letterNumber,
        issued_at: now.toISOString(),
        doctor_name: doctorName.trim() || profile?.full_name || 'Dokter Pemeriksa',
        doctor_sip: doctorSip.trim() || null,
        purpose: letterType === 'sehat' ? purpose.trim() || null : null,
        diagnosis: (letterType === 'sakit' || letterType === 'rujukan') ? diagnosis.trim() || null : null,
        rest_days: letterType === 'sakit' ? Number(restDays) || 1 : null,
        rest_start_date: letterType === 'sakit' ? restStartDate || null : null,
        rest_end_date: letterType === 'sakit' ? restEndDate || null : null,
        referral_destination: letterType === 'rujukan' ? referralDestination.trim() || null : null,
        referral_department: letterType === 'rujukan' ? referralDepartment.trim() || null : null,
        referral_reason: letterType === 'rujukan' ? referralReason.trim() || null : null,
        death_datetime: letterType === 'kematian' && deathDatetime ? new Date(deathDatetime).toISOString() : null,
        cause_of_death: letterType === 'kematian' ? causeOfDeath.trim() || null : null,
        notes: notes.trim() || null,
        created_by: profile?.profilePersisted ? profile.id : null
      };

      if (effectivePuskesmasId) {
        payload.puskesmas_id = effectivePuskesmasId;
      }

      const { data, error } = await supabase
        .from('medical_letters')
        .insert(payload)
        .select()
        .single();

      if (error) throw error;

      savedLetter = data;
      await logAudit('CREATE', 'medical_letters', data.id, null, payload);
      handleDownloadPdf(data);
      onSaved(data);
    } catch (err) {
      console.error('Gagal menyimpan surat medis:', err);
      errorMsg = err?.message || 'Gagal menyimpan surat medis.';
    } finally {
      saving = false;
    }
  }
</script>

{#if open}
  <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4">
    <div class="bg-white rounded-2xl shadow-xl w-full max-w-2xl max-h-[90vh] overflow-y-auto">
      <div class="flex items-center justify-between px-6 py-4 border-b border-gray-200">
        <div>
          <h2 class="text-lg font-bold text-gray-900">Buat Surat Keterangan / Rujukan</h2>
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
        <div>
          <span class="label">Jenis Surat <span class="text-red-500">*</span></span>
          <div class="grid grid-cols-2 sm:grid-cols-4 gap-2 mt-1">
            {#each letterTypes as lt}
              <button
                type="button"
                class="px-3 py-2 rounded-xl border text-xs font-semibold transition-colors {letterType === lt.value
                  ? 'border-emerald-500 bg-emerald-50 text-emerald-800'
                  : 'border-gray-200 text-gray-600 hover:bg-gray-50'}"
                onclick={() => {
                  letterType = lt.value;
                  savedLetter = null;
                }}
              >
                {lt.label}
              </button>
            {/each}
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label for="ml-doctor-name" class="label">Dokter Pemeriksa</label>
            <input
              id="ml-doctor-name"
              type="text"
              bind:value={doctorName}
              class="input-field"
              placeholder="dr. Nama Dokter"
            />
          </div>
          <div>
            <label for="ml-doctor-sip" class="label">SIP / NIP Dokter</label>
            <input
              id="ml-doctor-sip"
              type="text"
              bind:value={doctorSip}
              class="input-field"
              placeholder="Opsional"
            />
          </div>
        </div>

        {#if letterType === 'sehat'}
          <div>
            <label for="ml-purpose" class="label">Keperluan Surat Sehat</label>
            <input
              id="ml-purpose"
              type="text"
              bind:value={purpose}
              class="input-field"
              placeholder="Contoh: Melamar pekerjaan, pendaftaran sekolah, pembuatan SIM..."
            />
          </div>
        {:else if letterType === 'sakit'}
          <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
            <div>
              <label for="ml-rest-days" class="label">Lama Istirahat (Hari) <span class="text-red-500">*</span></label>
              <input
                id="ml-rest-days"
                type="number"
                min="1"
                max="30"
                bind:value={restDays}
                required
                class="input-field"
              />
            </div>
            <div>
              <label for="ml-rest-start" class="label">Tanggal Mulai</label>
              <input id="ml-rest-start" type="date" bind:value={restStartDate} class="input-field" />
            </div>
            <div>
              <label for="ml-rest-end" class="label">Tanggal Selesai</label>
              <input id="ml-rest-end" type="date" bind:value={restEndDate} class="input-field" />
            </div>
          </div>
          <div>
            <label for="ml-sakit-diagnosis" class="label">Diagnosis (Opsional)</label>
            <input
              id="ml-sakit-diagnosis"
              type="text"
              bind:value={diagnosis}
              class="input-field"
              placeholder="Contoh: ISPA, Demam Tifoid..."
            />
          </div>
        {:else if letterType === 'kematian'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label for="ml-death-dt" class="label">Waktu Kematian <span class="text-red-500">*</span></label>
              <input
                id="ml-death-dt"
                type="datetime-local"
                bind:value={deathDatetime}
                required
                class="input-field"
              />
            </div>
            <div>
              <label for="ml-cause-death" class="label">Penyebab Kematian <span class="text-red-500">*</span></label>
              <input
                id="ml-cause-death"
                type="text"
                bind:value={causeOfDeath}
                required
                class="input-field"
                placeholder="Penyebab langsung / dasar kematian"
              />
            </div>
          </div>
        {:else if letterType === 'rujukan'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label for="ml-ref-dest" class="label">RS / Faskes Tujuan <span class="text-red-500">*</span></label>
              <input
                id="ml-ref-dest"
                type="text"
                bind:value={referralDestination}
                required
                class="input-field"
                placeholder="Contoh: RSUD dr. Soetomo"
              />
            </div>
            <div>
              <label for="ml-ref-dept" class="label">Poli / Bagian Tujuan</label>
              <input
                id="ml-ref-dept"
                type="text"
                bind:value={referralDepartment}
                class="input-field"
                placeholder="Contoh: Poli Penyakit Dalam, IGD, Bedah"
              />
            </div>
          </div>
          <div>
            <label for="ml-ref-diag" class="label">Diagnosis Sementara</label>
            <input
              id="ml-ref-diag"
              type="text"
              bind:value={diagnosis}
              class="input-field"
              placeholder="Diagnosis kerja / kode ICD-10"
            />
          </div>
          <div>
            <label for="ml-ref-reason" class="label">Alasan Rujukan &amp; Terapi yang Sudah Diberikan</label>
            <textarea
              id="ml-ref-reason"
              rows="2"
              bind:value={referralReason}
              class="input-field"
              placeholder="Indikasi rujukan, hasil pemeriksaan awal, obat/tindakan yang telah diberikan..."
            ></textarea>
          </div>
        {/if}

        <div>
          <label for="ml-notes" class="label">Catatan Tambahan</label>
          <textarea
            id="ml-notes"
            rows="2"
            bind:value={notes}
            class="input-field"
            placeholder="Catatan tambahan (opsional)..."
          ></textarea>
        </div>

        {#if errorMsg}
          <div class="p-3 bg-red-50 border border-red-200 rounded-xl text-sm text-red-700">
            {errorMsg}
          </div>
        {/if}

        {#if savedLetter}
          <div class="p-3 bg-emerald-50 border border-emerald-200 rounded-xl text-sm text-emerald-700 flex items-center justify-between gap-2">
            <span>Surat <strong class="font-mono">{savedLetter.letter_number}</strong> berhasil disimpan &amp; diunduh.</span>
            <button
              type="button"
              class="btn-secondary btn-sm shrink-0"
              onclick={() => handleDownloadPdf(savedLetter)}
            >
              Unduh Ulang PDF
            </button>
          </div>
        {/if}

        <div class="flex items-center justify-end gap-2 pt-3 border-t border-gray-200">
          <button type="button" class="btn-secondary btn-sm" onclick={onClose}>
            {savedLetter ? 'Tutup' : 'Batal'}
          </button>
          {#if !savedLetter}
            <button type="submit" class="btn-primary btn-sm" disabled={saving}>
              {saving ? 'Menyimpan...' : 'Simpan & Cetak PDF'}
            </button>
          {/if}
        </div>
      </form>
    </div>
  </div>
{/if}

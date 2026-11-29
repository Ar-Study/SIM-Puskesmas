<script>
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDateTime, generateQueueNumber, isIgdClinic, isIgdVisit } from '$lib/utils/helpers';
  import { IGD_TRIAGE_LEVELS } from '$lib/utils/constants';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  let visits = $state([]);
  let igdClinic = $state(null);
  let doctors = $state([]);
  let payors = $state([]);
  let loading = $state(true);
  let saving = $state(false);
  let search = $state('');
  let filterTriage = $state('all');
  let filterDate = $state(getLocalDateString());

  // Quick IGD Registration Modal
  let showRegisterModal = $state(false);
  let patientSearch = $state('');
  let foundPatient = $state(null);
  let searchNotice = $state('');
  let modalError = $state('');
  let form = $state({
    full_name: '',
    gender: 'L',
    date_of_birth: '',
    nik: '',
    phone: '',
    triage_level: 'merah',
    triage_notes: '',
    doctor_id: '',
    payor_id: '',
    open_immediately: true
  });

  function appPath(path) {
    return `${base}${path}`;
  }

  function getTriageInfo(level) {
    return IGD_TRIAGE_LEVELS.find(t => t.value === level) || null;
  }

  let filteredVisits = $derived(
    visits.filter(v => {
      const q = search.toLowerCase();
      const matchSearch = !search ||
        v.visit_id?.toLowerCase().includes(q) ||
        v.queue_number?.toLowerCase().includes(q) ||
        v.patients?.full_name?.toLowerCase().includes(q) ||
        v.patients?.no_rm?.toLowerCase().includes(q);
      const matchTriage = filterTriage === 'all' || v.triage_level === filterTriage;
      return matchSearch && matchTriage;
    })
  );

  let stats = $derived({
    total: visits.length,
    merah: visits.filter(v => v.triage_level === 'merah').length,
    kuning: visits.filter(v => v.triage_level === 'kuning').length,
    hijau: visits.filter(v => v.triage_level === 'hijau').length,
    waiting: visits.filter(v => v.status_periksa === '0').length
  });

  async function loadData(dateValue = filterDate) {
    loading = true;
    try {
      let visitQuery = supabase
        .from('patient_visitations')
        .select(`
          *,
          patients (patient_id, full_name, no_rm, gender, phone, nik),
          clinics (clinic_id, name, kd_poli_bpjs, queue_prefix),
          employees (employee_id, full_name),
          inpatient_admissions (admission_id, status, bed_id)
        `)
        .order('visit_date', { ascending: false });

      if (dateValue) {
        const start = new Date(`${dateValue}T00:00:00`).toISOString();
        const end = new Date(`${dateValue}T23:59:59.999`).toISOString();
        visitQuery = visitQuery.gte('visit_date', start).lte('visit_date', end);
      } else {
        visitQuery = visitQuery.limit(200);
      }

      const [visitRes, clinicRes, doctorRes, payorRes] = await Promise.all([
        visitQuery,
        supabase.from('clinics').select('*').eq('is_active', true).order('name'),
        supabase.from('employees').select('*').eq('role', 'dokter').eq('is_active', true).order('full_name'),
        supabase.from('payors').select('*').eq('is_active', true).order('name')
      ]);

      if (visitRes.error) throw visitRes.error;
      const allClinics = clinicRes.data || [];
      igdClinic = allClinics.find(c => isIgdClinic(c)) || allClinics[0] || null;
      doctors = doctorRes.data || [];
      payors = payorRes.data || [];
      visits = (visitRes.data || []).filter(v => isIgdVisit(v));
    } catch (e) {
      console.error('Gagal memuat data IGD:', e);
    } finally {
      loading = false;
    }
  }

  function openQuickRegister() {
    patientSearch = '';
    foundPatient = null;
    searchNotice = '';
    modalError = '';
    form = {
      full_name: '',
      gender: 'L',
      date_of_birth: '',
      nik: '',
      phone: '',
      triage_level: 'merah',
      triage_notes: '',
      doctor_id: doctors[0]?.employee_id || '',
      payor_id: payors[0]?.payor_id || '',
      open_immediately: true
    };
    showRegisterModal = true;
  }

  async function lookupPatient() {
    const q = patientSearch.trim();
    if (!q) return;
    searchNotice = '';
    const { data } = await supabase
      .from('patients')
      .select('*')
      .or(`nik.eq.${q},no_rm.eq.${q}`)
      .limit(1)
      .maybeSingle();

    if (data) {
      foundPatient = data;
      form.full_name = data.full_name;
      form.gender = data.gender;
      form.date_of_birth = data.date_of_birth;
      form.nik = data.nik || '';
      form.phone = data.phone || '';
      form.payor_id = data.payor_id || form.payor_id;
      searchNotice = `Pasien ditemukan: ${data.full_name} (${data.no_rm})`;
    } else {
      foundPatient = null;
      if (/^\d{8,}$/.test(q)) form.nik = q;
      searchNotice = 'Pasien tidak ditemukan. Isi data singkat pasien baru di bawah.';
    }
  }

  async function submitIgdVisit(e) {
    e.preventDefault();
    modalError = '';
    if (!igdClinic) {
      modalError = 'Klinik/Unit IGD belum tersedia di Master Data Poli.';
      return;
    }
    saving = true;
    try {
      let patientId = foundPatient?.patient_id;
      if (!patientId) {
        if (!form.full_name.trim()) throw new Error('Nama pasien harus diisi');
        if (!form.date_of_birth) throw new Error('Tanggal lahir harus diisi');

        const cleanNik = form.nik?.trim() || null;
        if (cleanNik) {
          const { data: existingNik } = await supabase
            .from('patients')
            .select('patient_id, no_rm, full_name')
            .eq('nik', cleanNik)
            .limit(1)
            .maybeSingle();
          if (existingNik) {
            throw new Error(`NIK ${cleanNik} sudah terdaftar atas nama ${existingNik.full_name} (${existingNik.no_rm}). Cari via kolom pencarian di atas.`);
          }
        }

        const { data: latestPatients } = await supabase
          .from('patients')
          .select('no_rm')
          .order('created_at', { ascending: false })
          .limit(50);

        let maxRmNum = 0;
        for (const p of latestPatients || []) {
          const num = parseInt(String(p.no_rm || '').replace(/\D/g, ''), 10);
          if (!Number.isNaN(num) && num > maxRmNum) maxRmNum = num;
        }
        const noRm = 'RM' + String(maxRmNum + 1).padStart(5, '0');

        const { data: newPat, error: patErr } = await supabase
          .from('patients')
          .insert({
            no_rm: noRm,
            full_name: form.full_name.trim(),
            gender: form.gender,
            date_of_birth: form.date_of_birth,
            nik: cleanNik,
            phone: form.phone || null,
            payor_id: form.payor_id || null
          })
          .select()
          .single();
        if (patErr) throw patErr;
        patientId = newPat.patient_id;
      }

      const today = getLocalDateString();
      const { count: queueCount } = await supabase
        .from('queue_numbers')
        .select('id', { count: 'exact', head: true })
        .eq('clinic_id', igdClinic.clinic_id)
        .eq('queue_date', today);

      const queueNumber = generateQueueNumber((queueCount || 0) + 1, igdClinic.queue_prefix || 'E');

      const { data: visitData, error: visitErr } = await supabase
        .from('patient_visitations')
        .insert({
          patient_id: patientId,
          clinic_id: igdClinic.clinic_id,
          doctor_id: form.doctor_id || null,
          queue_number: queueNumber,
          status_pembayaran: '0',
          status_periksa: '0',
          status_keluar: '0',
          visit_type: 'igd',
          triage_level: form.triage_level,
          triage_notes: form.triage_notes || null,
          payor_id: form.payor_id || null,
          kd_poli_bpjs: igdClinic.kd_poli_bpjs || 'IGD',
          kode_antrean: igdClinic.kode_antrean || 'E',
          description: form.triage_notes || 'Kunjungan Gawat Darurat (IGD)'
        })
        .select()
        .single();
      if (visitErr) throw visitErr;

      await supabase.from('queue_numbers').insert({
        queue_date: today,
        queue_number: queueNumber,
        clinic_id: igdClinic.clinic_id,
        patient_id: patientId,
        visit_id: visitData.visit_id,
        status: 'waiting'
      });

      showRegisterModal = false;
      if (form.open_immediately) {
        goto(appPath(`/rawat-jalan/${visitData.visit_id}`));
      } else {
        await loadData(filterDate);
      }
    } catch (err) {
      modalError = err.message || 'Gagal mendaftarkan pasien IGD';
    } finally {
      saving = false;
    }
  }

  $effect(() => {
    const current = filterDate;
    loadData(current);
  });
</script>

<svelte:head>
  <title>IGD / Gawat Darurat - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
    <div>
      <div class="flex items-center gap-2">
        <h1 class="text-xl sm:text-2xl font-bold text-gray-900">IGD / Gawat Darurat</h1>
        <span class="badge badge-danger">Unit Emergensi</span>
      </div>
      <p class="text-sm text-gray-500 mt-1">
        Triase cepat, perawatan darurat, tindakan, lab, radiologi, resep, hingga transfer rawat inap
      </p>
    </div>

    <button type="button" onclick={openQuickRegister} class="btn-danger w-fit">
      <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
        <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
      </svg>
      Daftar Pasien IGD Cepat
    </button>
  </div>

  <!-- Triage Summary Cards -->
  <div class="grid grid-cols-2 lg:grid-cols-4 gap-4">
    <div class="card border-l-4 border-red-500">
      <p class="text-xs font-medium text-gray-500">Triase Merah (Emergensi)</p>
      <p class="text-2xl font-bold text-red-600 mt-1">{stats.merah}</p>
    </div>
    <div class="card border-l-4 border-amber-500">
      <p class="text-xs font-medium text-gray-500">Triase Kuning (Urgensi)</p>
      <p class="text-2xl font-bold text-amber-600 mt-1">{stats.kuning}</p>
    </div>
    <div class="card border-l-4 border-emerald-500">
      <p class="text-xs font-medium text-gray-500">Triase Hijau (Non-Urgensi)</p>
      <p class="text-2xl font-bold text-emerald-600 mt-1">{stats.hijau}</p>
    </div>
    <div class="card border-l-4 border-primary-500">
      <p class="text-xs font-medium text-gray-500">Total / Menunggu Tindakan</p>
      <p class="text-2xl font-bold text-gray-900 mt-1">{stats.total} <span class="text-sm font-normal text-gray-400">({stats.waiting} menunggu)</span></p>
    </div>
  </div>

  <div class="card">
    <div class="flex flex-col lg:flex-row gap-3 mb-6">
      <div class="flex-1 relative">
        <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
        </svg>
        <input type="text" bind:value={search} placeholder="Cari ID Kunjungan, No RM, atau Nama Pasien..." class="input-field pl-10" />
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <input type="date" bind:value={filterDate} aria-label="Filter tanggal" class="input-field w-full sm:w-44" />
        <button
          type="button"
          onclick={() => (filterDate = getLocalDateString())}
          class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {filterDate === getLocalDateString() ? 'bg-red-600 text-white border-red-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
        >
          Hari Ini
        </button>
        <button
          type="button"
          onclick={() => (filterDate = '')}
          class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {!filterDate ? 'bg-red-600 text-white border-red-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
        >
          Semua
        </button>
        <select bind:value={filterTriage} class="select-field w-full sm:w-44">
          <option value="all">Semua Triase</option>
          {#each IGD_TRIAGE_LEVELS as t}
            <option value={t.value}>{t.short}</option>
          {/each}
        </select>
      </div>
    </div>

    {#if loading}
      <div class="flex items-center justify-center h-64">
        <div class="w-8 h-8 border-4 border-red-200 border-t-red-600 rounded-full animate-spin"></div>
      </div>
    {:else if filteredVisits.length === 0}
      <div class="text-center py-12 text-gray-400">
        <p class="font-medium">Belum ada pasien IGD pada periode ini</p>
        <p class="text-xs mt-1">Gunakan tombol "Daftar Pasien IGD Cepat" untuk mendaftarkan pasien gawat darurat.</p>
      </div>
    {:else}
      <div class="overflow-x-auto">
        <table class="w-full">
          <thead>
            <tr>
              <th class="table-header px-4 py-3 text-left">ID / Antrean</th>
              <th class="table-header px-4 py-3 text-left">Triase</th>
              <th class="table-header px-4 py-3 text-left">Pasien</th>
              <th class="table-header px-4 py-3 text-left">Keluhan / Catatan</th>
              <th class="table-header px-4 py-3 text-left">Dokter</th>
              <th class="table-header px-4 py-3 text-left">Waktu Masuk</th>
              <th class="table-header px-4 py-3 text-left">Status</th>
              <th class="table-header px-4 py-3 text-center">Aksi</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredVisits as v}
              {@const triage = getTriageInfo(v.triage_level)}
              {@const activeAdmission = v.inpatient_admissions?.find(a => a.status === 'admitted') || v.inpatient_admissions?.[0]}
              <tr class="hover:bg-gray-50 cursor-pointer" onclick={() => goto(appPath(`/rawat-jalan/${v.visit_id}`))}>
                <td class="table-cell space-y-1">
                  <div class="font-mono text-xs font-semibold text-gray-700">{v.visit_id}</div>
                  <QueueBadge queueNumber={v.queue_number} />
                </td>
                <td class="table-cell">
                  {#if triage}
                    <span class="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-semibold border {triage.badgeClass}">
                      <span class="w-2 h-2 rounded-full {triage.dotClass}"></span>
                      {triage.short}
                    </span>
                  {:else}
                    <span class="badge badge-danger">IGD (Belum Triase)</span>
                  {/if}
                </td>
                <td class="table-cell">
                  <p class="font-medium text-gray-900">{v.patients?.full_name || '-'}</p>
                  <p class="text-xs font-mono text-gray-500">{v.patients?.no_rm || '-'}</p>
                </td>
                <td class="table-cell text-xs text-gray-600 max-w-xs truncate">{v.triage_notes || v.description || '-'}</td>
                <td class="table-cell text-sm">{v.employees?.full_name || '-'}</td>
                <td class="table-cell text-xs text-gray-500 whitespace-nowrap">{formatDateTime(v.visit_date)}</td>
                <td class="table-cell">
                  <span class="badge {v.status_periksa === '1' ? 'badge-success' : 'badge-warning'}">
                    {v.status_periksa === '1' ? 'Selesai Periksa' : 'Dalam Penanganan'}
                  </span>
                </td>
                <td class="table-cell text-center" onclick={(e) => e.stopPropagation()}>
                  <div class="inline-flex items-center gap-2">
                    <a href={appPath(`/rawat-jalan/${v.visit_id}`)} class="btn-primary btn-sm">
                      Perawatan IGD
                    </a>
                    {#if activeAdmission}
                      <a href={appPath(`/rawat-inap/${activeAdmission.admission_id}`)} class="btn-secondary btn-sm">
                        Lihat Ranap
                      </a>
                    {:else}
                      <a href={appPath(`/rawat-inap/admit?visit_id=${v.visit_id}`)} class="btn-secondary btn-sm">
                        Ke Ranap
                      </a>
                    {/if}
                  </div>
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {/if}
  </div>
</div>

{#if showRegisterModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showRegisterModal = false)}>
    <div class="bg-white rounded-2xl shadow-modal max-w-xl w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <div>
          <h3 class="text-lg font-bold text-gray-900">Pendaftaran & Triase IGD Cepat</h3>
          <p class="text-xs text-gray-500">Cari pasien lama atau input cepat pasien emergensi</p>
        </div>
        <button type="button" onclick={() => (showRegisterModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>

      <form onsubmit={submitIgdVisit} class="p-6 space-y-4">
        {#if modalError}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-700">{modalError}</div>
        {/if}

        <div class="flex gap-2">
          <input
            type="text"
            bind:value={patientSearch}
            placeholder="Cari pasien lama (NIK atau No. RM)..."
            class="input-field flex-1"
            onkeydown={(e) => { if (e.key === 'Enter') { e.preventDefault(); lookupPatient(); } }}
          />
          <button type="button" onclick={lookupPatient} class="btn-secondary shrink-0">Cari</button>
        </div>
        {#if searchNotice}
          <p class="text-xs {foundPatient ? 'text-emerald-700 font-medium' : 'text-gray-500'}">{searchNotice}</p>
        {/if}

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Nama Pasien *</label>
            <input type="text" bind:value={form.full_name} disabled={Boolean(foundPatient)} required class="input-field disabled:bg-gray-100" />
          </div>
          <div>
            <label class="label">NIK</label>
            <input type="text" bind:value={form.nik} disabled={Boolean(foundPatient)} class="input-field disabled:bg-gray-100" placeholder="Opsional saat gawat darurat" />
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
          <div>
            <label class="label">Jenis Kelamin</label>
            <select bind:value={form.gender} disabled={Boolean(foundPatient)} class="select-field disabled:bg-gray-100">
              <option value="L">Laki-laki</option>
              <option value="P">Perempuan</option>
            </select>
          </div>
          <div>
            <label class="label">Tanggal Lahir *</label>
            <input type="date" bind:value={form.date_of_birth} disabled={Boolean(foundPatient)} required class="input-field disabled:bg-gray-100" />
          </div>
          <div>
            <label class="label">No. HP / Keluarga</label>
            <input type="text" bind:value={form.phone} disabled={Boolean(foundPatient)} class="input-field disabled:bg-gray-100" />
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Prioritas Triase IGD *</label>
            <select bind:value={form.triage_level} class="select-field">
              {#each IGD_TRIAGE_LEVELS as t}
                <option value={t.value}>{t.label}</option>
              {/each}
            </select>
          </div>
          <div>
            <label class="label">Dokter Jaga</label>
            <select bind:value={form.doctor_id} class="select-field">
              <option value="">-- Pilih Dokter --</option>
              {#each doctors as d}
                <option value={d.employee_id}>{d.full_name}</option>
              {/each}
            </select>
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Penjamin</label>
            <select bind:value={form.payor_id} class="select-field">
              <option value="">Umum</option>
              {#each payors as p}
                <option value={p.payor_id}>{p.name}</option>
              {/each}
            </select>
          </div>
          <div>
            <label class="label">Keluhan Utama / Kondisi Masuk</label>
            <input type="text" bind:value={form.triage_notes} class="input-field" placeholder="Contoh: Sesak napas, nyeri dada, trauma..." />
          </div>
        </div>

        <label class="flex items-center gap-2 text-xs text-gray-700 pt-1">
          <input type="checkbox" bind:checked={form.open_immediately} class="rounded border-gray-300" />
          Langsung buka Workstation Perawatan IGD setelah simpan
        </label>

        <div class="flex justify-end gap-3 pt-4 border-t border-gray-200">
          <button type="button" onclick={() => (showRegisterModal = false)} class="btn-secondary">Batal</button>
          <button type="submit" disabled={saving} class="btn-danger">
            {saving ? 'Menyimpan...' : 'Daftarkan ke IGD'}
          </button>
        </div>
      </form>
    </div>
  </div>
{/if}

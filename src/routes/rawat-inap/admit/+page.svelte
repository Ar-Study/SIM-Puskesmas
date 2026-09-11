<script>
  import { onMount } from 'svelte';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { page } from '$app/state';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, logAudit } from '$lib/auth';
  import { formatDate, debounce } from '$lib/utils/helpers';
  import { ADMISSION_TYPES } from '$lib/utils/constants';

  let loading = $state(true);
  let saving = $state(false);
  let error = $state('');
  let user = $state(null);

  let rooms = $state([]);
  let beds = $state([]);
  let doctors = $state([]);

  let selectedRoom = $state('');
  let availableBeds = $derived(beds.filter(b => b.status === 'available'));

  // Kunjungan Rawat Jalan / IGD
  let visitSearch = $state('');
  let visitResults = $state([]);
  let recentVisits = $state([]);
  let searchingVisit = $state(false);
  let selectedVisit = $state(null);

  let form = $state({
    bed_id: '',
    admission_type: 'emergency',
    expected_discharge_date: '',
    doctor_id: '',
    notes: ''
  });

  function appPath(path) {
    return `${base}${path}`;
  }

  async function loadMaster() {
    loading = true;
    try {
      const bedParam = page.url.searchParams.get('bed') || '';
      const visitParam = page.url.searchParams.get('visit_id') || '';

      const [roomsRes, bedsRes, doctorRes] = await Promise.all([
        supabase.from('inpatient_rooms').select('*').eq('is_active', true).order('floor').order('name'),
        supabase.from('inpatient_beds').select('*, inpatient_rooms(name)').eq('is_active', true).eq('status', 'available').order('bed_number'),
        supabase.from('employees').select('employee_id, full_name, specialization').eq('role', 'dokter').eq('is_active', true).order('full_name')
      ]);

      if (roomsRes.error) throw roomsRes.error;
      if (bedsRes.error) throw bedsRes.error;
      if (doctorRes.error) throw doctorRes.error;

      rooms = roomsRes.data || [];
      beds = bedsRes.data || [];
      doctors = doctorRes.data || [];

      if (bedParam && beds.find(b => b.bed_id === bedParam)) {
        form.bed_id = bedParam;
        const bed = beds.find(b => b.bed_id === bedParam);
        selectedRoom = bed.room_id;
      }

      // Load recent Rawat Jalan / IGD visits
      await loadRecentVisits();

      // If visit_id is passed via URL parameter, auto-select it
      if (visitParam) {
        await selectVisitById(visitParam);
      }
    } catch (e) {
      console.error('Gagal memuat data master:', e);
      error = 'Gagal memuat data master: ' + e.message;
    } finally {
      loading = false;
    }
  }

  async function loadRecentVisits() {
    try {
      const today = new Date().toISOString().split('T')[0];
      const { data, error: err } = await supabase
        .from('patient_visitations')
        .select(`
          visit_id,
          visit_date,
          visit_type,
          status_periksa,
          status_pembayaran,
          patient_id,
          doctor_id,
          clinic_id,
          description,
          patients (patient_id, full_name, no_rm, nik, gender, date_of_birth),
          clinics (clinic_id, name),
          employees (employee_id, full_name),
          inpatient_admissions (admission_id, status)
        `)
        .gte('visit_date', today)
        .order('created_at', { ascending: false })
        .limit(15);

      if (err) throw err;
      // Filter out visits that are already actively admitted
      recentVisits = (data || []).filter(v => !v.inpatient_admissions?.some(a => a.status === 'admitted'));
    } catch (e) {
      console.error('Gagal memuat kunjungan terbaru:', e);
    }
  }

  async function selectVisitById(visitId) {
    try {
      searchingVisit = true;
      const { data, error: err } = await supabase
        .from('patient_visitations')
        .select(`
          visit_id,
          visit_date,
          visit_type,
          status_periksa,
          status_pembayaran,
          patient_id,
          doctor_id,
          clinic_id,
          description,
          patients (patient_id, full_name, no_rm, nik, gender, date_of_birth),
          clinics (clinic_id, name),
          employees (employee_id, full_name),
          inpatient_admissions (admission_id, status)
        `)
        .eq('visit_id', visitId)
        .single();

      if (err) throw err;
      if (data) {
        selectVisit(data);
      }
    } catch (e) {
      console.error('Kunjungan tidak ditemukan:', e);
      error = `Kunjungan ID ${visitId} tidak ditemukan.`;
    } finally {
      searchingVisit = false;
    }
  }

  const searchVisit = debounce(async (q) => {
    if (!q || q.trim().length < 2) {
      visitResults = [];
      return;
    }
    searchingVisit = true;
    try {
      const trimmed = q.trim();
      let query = supabase
        .from('patient_visitations')
        .select(`
          visit_id,
          visit_date,
          visit_type,
          status_periksa,
          status_pembayaran,
          patient_id,
          doctor_id,
          clinic_id,
          description,
          patients!inner (patient_id, full_name, no_rm, nik, gender, date_of_birth),
          clinics (clinic_id, name),
          employees (employee_id, full_name),
          inpatient_admissions (admission_id, status)
        `)
        .order('created_at', { ascending: false })
        .limit(20);

      if (trimmed.toLowerCase().startsWith('vst-')) {
        query = query.ilike('visit_id', `%${trimmed}%`);
      } else {
        query = query.or(`visit_id.ilike.%${trimmed}%,patients.full_name.ilike.%${trimmed}%,patients.no_rm.ilike.%${trimmed}%,patients.nik.ilike.%${trimmed}%`);
      }

      const { data, error: err } = await query;
      if (err) throw err;

      // Filter out visits that already have an active admission
      visitResults = (data || []).filter(v => !v.inpatient_admissions?.some(a => a.status === 'admitted'));
    } catch (e) {
      console.error('Gagal cari kunjungan rawat jalan:', e);
    } finally {
      searchingVisit = false;
    }
  }, 400);

  function handleVisitSearch() {
    searchVisit(visitSearch);
  }

  function selectVisit(v) {
    selectedVisit = v;
    visitSearch = `${v.visit_id} - ${v.patients?.full_name} (${v.patients?.no_rm})`;
    visitResults = [];

    // Pre-fill doctor if available
    if (v.doctor_id && doctors.some(d => d.employee_id === v.doctor_id)) {
      form.doctor_id = v.doctor_id;
    }

    // Set admission type based on clinic
    if (v.clinic_id === 'POL-IGD' || v.visit_type === 'igd') {
      form.admission_type = 'emergency';
    } else {
      form.admission_type = 'transfer';
    }

    if (v.description) {
      form.notes = v.description;
    }
  }

  function clearVisit() {
    selectedVisit = null;
    visitSearch = '';
    visitResults = [];
  }

  function bedsOfRoom(roomId) {
    return availableBeds.filter(b => b.room_id === roomId);
  }

  async function handleSubmit() {
    error = '';
    if (!selectedVisit) {
      error = 'Pilih Kunjungan Rawat Jalan / IGD terlebih dahulu';
      return;
    }
    if (!form.bed_id) {
      error = 'Pilih kamar dan tempat tidur terlebih dahulu';
      return;
    }
    saving = true;
    try {
      const bed = beds.find(b => b.bed_id === form.bed_id);
      if (!bed || bed.status !== 'available') {
        throw new Error('Tempat tidur sudah tidak tersedia');
      }

      const now = new Date().toISOString();
      const visitId = selectedVisit.visit_id;

      // Update visitasi pasien yang sudah ada: tandai bahwa pasien kini berlanjut ke rawat inap
      const { error: visitUpdateErr } = await supabase
        .from('patient_visitations')
        .update({
          visit_type: 'rawat_inap',
          doctor_id: form.doctor_id || selectedVisit.doctor_id || null,
          updated_at: now
        })
        .eq('visit_id', visitId);

      if (visitUpdateErr) {
        console.warn('Gagal update visit_type:', visitUpdateErr);
      }

      // Masukkan data admisi rawat inap langsung mengikat visit_id Rawat Jalan tersebut
      const { data: admission, error: admErr } = await supabase
        .from('inpatient_admissions')
        .insert({
          visit_id: visitId,
          patient_id: selectedVisit.patient_id,
          bed_id: form.bed_id,
          doctor_id: form.doctor_id || null,
          admission_type: form.admission_type,
          admission_date: now,
          expected_discharge_date: form.expected_discharge_date || null,
          notes: form.notes || null,
          status: 'admitted',
          created_by: user?.profile?.profilePersisted ? user.id : null
        })
        .select()
        .single();

      if (admErr) throw admErr;

      // Ubah status bed menjadi occupied
      const { error: bedErr } = await supabase
        .from('inpatient_beds')
        .update({ status: 'occupied' })
        .eq('bed_id', form.bed_id);

      if (bedErr) throw bedErr;

      await logAudit('CREATE', 'inpatient_admissions', admission.admission_id, null, {
        visit_id: visitId,
        patient_id: selectedVisit.patient_id,
        bed_id: form.bed_id
      });

      goto(appPath(`/rawat-inap/${admission.admission_id}`));
    } catch (e) {
      console.error('Admisi gagal:', e);
      error = e.message || 'Gagal melakukan admisi pasien';
    } finally {
      saving = false;
    }
  }

  onMount(async () => {
    try {
      const currentUser = await getCurrentUser();
      if (currentUser) user = currentUser;
    } catch (e) {
      console.error('Auth error:', e);
    }
    await loadMaster();
  });
</script>

<svelte:head>
  <title>Admisi Rawat Inap - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <div class="flex items-center gap-4">
    <a href={appPath('/rawat-inap')} class="flex items-center justify-center w-10 h-10 rounded-lg text-gray-500 hover:bg-gray-100 transition-colors">
      <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
        <path stroke-linecap="round" stroke-linejoin="round" d="M10.5 19.5 3 12m0 0 7.5-7.5M3 12h18" />
      </svg>
    </a>
    <div>
      <h1 class="text-2xl font-bold text-gray-900">Admisi Pasien Rawat Inap</h1>
      <p class="text-sm text-gray-500 mt-1">Alur: Pilih ID Rawat Jalan / IGD (vst-...) &gt; Alokasi Bed &gt; Selesai</p>
    </div>
  </div>

  {#if loading}
    <div class="flex items-center justify-center h-64">
      <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
    </div>
  {:else}
    <form onsubmit={(e) => { e.preventDefault(); handleSubmit(); }} class="space-y-6">
      
      <!-- 1. KUNJUNGAN RAWAT JALAN / IGD -->
      <div class="card space-y-4">
        <div class="flex items-center justify-between">
          <div>
            <h2 class="text-lg font-semibold text-gray-900">1. Pilih Kunjungan Rawat Jalan / IGD</h2>
            <p class="text-xs text-gray-500 mt-0.5">Pilih ID Rawat Jalan (vst-...) pasien yang akan dipindahkan ke rawat inap</p>
          </div>
          {#if selectedVisit}
            <span class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-semibold bg-emerald-100 text-emerald-800">
              <svg class="w-3.5 h-3.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M4.5 12.75l6 6 9-13.5" />
              </svg>
              Kunjungan Terpilih
            </span>
          {/if}
        </div>

        {#if !selectedVisit}
          <div class="space-y-3">
            <div>
              <label class="label">Cari ID Rawat Jalan (vst-...), No RM, NIK, atau Nama</label>
              <div class="relative">
                <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="m21 21-5.197-5.197m0 0A7.5 7.5 0 1 0 5.196 5.196a7.5 7.5 0 0 0 10.607 10.607Z" />
                </svg>
                <input
                  type="text"
                  class="input-field pl-10 font-mono text-sm"
                  placeholder="Ketik VST-..., nomor RM, NIK, atau nama pasien..."
                  bind:value={visitSearch}
                  oninput={handleVisitSearch}
                />
              </div>
              {#if searchingVisit}
                <p class="text-xs text-gray-400 mt-1">Mencari kunjungan aktif...</p>
              {/if}
            </div>

            <!-- Hasil Pencarian -->
            {#if visitResults.length > 0}
              <div class="border border-emerald-200 rounded-xl max-h-60 overflow-y-auto bg-white shadow-md divide-y divide-gray-100">
                {#each visitResults as v}
                  {@const isIgd = v.clinic_id === 'POL-IGD' || v.visit_type === 'igd'}
                  <button
                    type="button"
                    class="flex items-center justify-between w-full px-4 py-3 text-left hover:bg-emerald-50 transition-colors"
                    onclick={() => selectVisit(v)}
                  >
                    <div class="space-y-1">
                      <div class="flex items-center gap-2">
                        <span class="font-mono text-xs font-bold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                          {v.visit_id}
                        </span>
                        {#if isIgd}
                          <span class="px-2 py-0.5 rounded text-[11px] font-bold bg-red-100 text-red-700">IGD</span>
                        {:else}
                          <span class="px-2 py-0.5 rounded text-[11px] font-medium bg-purple-100 text-purple-700">{v.clinics?.name || 'Poli'}</span>
                        {/if}
                      </div>
                      <p class="text-sm font-semibold text-gray-900">{v.patients?.full_name}</p>
                      <p class="text-xs text-gray-500 font-mono">RM: {v.patients?.no_rm} | NIK: {v.patients?.nik || '-'} | Dokter: {v.employees?.full_name || '-'}</p>
                    </div>
                    <span class="btn-primary btn-sm text-xs py-1 px-3 shrink-0">Pilih ID Ini</span>
                  </button>
                {/each}
              </div>
            {/if}

            <!-- Rekomendasi Kunjungan Terbaru Hari Ini -->
            {#if recentVisits.length > 0 && visitResults.length === 0 && !visitSearch}
              <div class="pt-2">
                <p class="text-xs font-semibold text-gray-500 uppercase tracking-wider mb-2">
                  Kunjungan Rawat Jalan / IGD Hari Ini yang Siap Dipindah:
                </p>
                <div class="grid grid-cols-1 md:grid-cols-2 gap-2 max-h-48 overflow-y-auto pr-1">
                  {#each recentVisits as v}
                    {@const isIgd = v.clinic_id === 'POL-IGD' || v.visit_type === 'igd'}
                    <button
                      type="button"
                      class="flex items-center justify-between p-2.5 rounded-lg border border-gray-200 hover:border-emerald-400 hover:bg-emerald-50/50 text-left transition-all"
                      onclick={() => selectVisit(v)}
                    >
                      <div class="min-w-0 pr-2">
                        <div class="flex items-center gap-1.5 mb-0.5">
                          <span class="font-mono text-xs font-bold text-gray-800">{v.visit_id}</span>
                          <span class="text-[10px] px-1.5 py-0.2 rounded font-semibold {isIgd ? 'bg-red-100 text-red-700' : 'bg-blue-100 text-blue-700'}">
                            {isIgd ? 'IGD' : (v.clinics?.name || 'Poli')}
                          </span>
                        </div>
                        <p class="text-xs font-semibold text-gray-900 truncate">{v.patients?.full_name}</p>
                        <p class="text-[11px] text-gray-500 font-mono">RM: {v.patients?.no_rm}</p>
                      </div>
                      <span class="text-xs text-emerald-600 font-semibold shrink-0">Pilih &rarr;</span>
                    </button>
                  {/each}
                </div>
              </div>
            {/if}
          </div>
        {:else}
          <!-- Tampilan Kunjungan Terpilih -->
          {@const isIgd = selectedVisit.clinic_id === 'POL-IGD' || selectedVisit.visit_type === 'igd'}
          <div class="bg-emerald-50 border border-emerald-200 rounded-xl p-4 sm:p-5 flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
            <div class="space-y-1.5">
              <div class="flex flex-wrap items-center gap-2">
                <span class="font-mono text-xs font-bold px-2.5 py-1 rounded-md bg-emerald-700 text-white shadow-sm">
                  {selectedVisit.visit_id}
                </span>
                {#if isIgd}
                  <span class="px-2.5 py-0.5 rounded-full text-xs font-bold bg-red-100 text-red-700 border border-red-200">
                    Asal: IGD (Gawat Darurat)
                  </span>
                {:else}
                  <span class="px-2.5 py-0.5 rounded-full text-xs font-medium bg-purple-100 text-purple-700 border border-purple-200">
                    Asal: {selectedVisit.clinics?.name || 'Poli Rawat Jalan'}
                  </span>
                {/if}
                <span class="text-xs text-emerald-800">
                  Waktu: {formatDate(selectedVisit.visit_date)}
                </span>
              </div>
              <h3 class="text-lg font-bold text-emerald-950">{selectedVisit.patients?.full_name}</h3>
              <div class="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-emerald-800">
                <span>No RM: <strong class="font-mono">{selectedVisit.patients?.no_rm}</strong></span>
                <span>NIK: <strong class="font-mono">{selectedVisit.patients?.nik || '-'}</strong></span>
                <span>Gender: <strong>{selectedVisit.patients?.gender === 'L' ? 'Laki-laki' : 'Perempuan'}</strong></span>
                <span>Dokter Pemeriksa: <strong>{selectedVisit.employees?.full_name || '-'}</strong></span>
              </div>
            </div>
            <button
              type="button"
              class="btn-secondary btn-sm text-xs text-red-600 hover:text-red-700 border-red-200 hover:bg-red-50 shrink-0 self-start sm:self-center"
              onclick={clearVisit}
            >
              Ganti Kunjungan
            </button>
          </div>
        {/if}
      </div>

      <!-- 2. ALOKASI KAMAR & BED -->
      <div class="card space-y-4">
        <h2 class="text-lg font-semibold text-gray-900">2. Alokasi Kamar & Bed</h2>

        <div>
          <label class="label">Pilih Kamar</label>
          <select class="select-field" bind:value={selectedRoom}>
            <option value="">- Pilih Kamar -</option>
            {#each rooms as room}
              <option value={room.room_id} disabled={bedsOfRoom(room.room_id).length === 0}>
                {room.name} ({room.class} - Lantai {room.floor}) &mdash; {bedsOfRoom(room.room_id).length} bed tersedia
              </option>
            {/each}
          </select>
        </div>

        {#if selectedRoom}
          <div>
            <label class="label">Pilih Nomor Tempat Tidur (Bed)</label>
            <div class="grid grid-cols-4 sm:grid-cols-6 md:grid-cols-8 gap-3">
              {#each bedsOfRoom(selectedRoom) as bed}
                <button
                  type="button"
                  class="aspect-square rounded-xl border-2 flex items-center justify-center font-bold text-sm transition-all
                    {form.bed_id === bed.bed_id
                      ? 'bg-emerald-600 border-emerald-600 text-white shadow-md ring-2 ring-emerald-300'
                      : 'bg-emerald-50 border-emerald-300 text-emerald-700 hover:bg-emerald-100'}"
                  onclick={() => form.bed_id = bed.bed_id}
                >
                  {bed.bed_number}
                </button>
              {/each}
            </div>
            {#if bedsOfRoom(selectedRoom).length === 0}
              <p class="text-sm text-amber-600 mt-2">Tidak ada bed tersedia di kamar ini.</p>
            {/if}
          </div>
        {:else}
          <p class="text-sm text-gray-400">Pilih kamar untuk melihat ketersediaan tempat tidur.</p>
        {/if}

        <div class="grid grid-cols-1 md:grid-cols-3 gap-4">
          <div>
            <label class="label">Jenis Admisi</label>
            <select class="select-field" bind:value={form.admission_type}>
              {#each Object.entries(ADMISSION_TYPES) as [value, label]}
                <option value={value}>{label}</option>
              {/each}
            </select>
          </div>
          <div>
            <label class="label">Perkiraan Tanggal Pulang</label>
            <input type="date" class="input-field" bind:value={form.expected_discharge_date} />
          </div>
          <div>
            <label class="label">Dokter Penanggung Jawab Rawat Inap (DPJP)</label>
            <select class="select-field" bind:value={form.doctor_id}>
              <option value="">- Pilih Dokter DPJP -</option>
              {#each doctors as doctor}
                <option value={doctor.employee_id}>{doctor.full_name}{doctor.specialization ? ` (${doctor.specialization})` : ''}</option>
              {/each}
            </select>
          </div>
        </div>

        <div>
          <label class="label">Catatan Admisi / Diagnosis Masuk</label>
          <textarea
            class="input-field"
            rows="2"
            bind:value={form.notes}
            placeholder="Diagnosis masuk, instruksi perawatan awal, indikasi ranap..."
          ></textarea>
        </div>
      </div>

      {#if error}
        <div class="card bg-red-50 border-red-200">
          <div class="flex items-start gap-3">
            <svg class="w-5 h-5 text-red-500 mt-0.5 shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M12 8v4m0 4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
            </svg>
            <p class="text-sm text-red-700">{error}</p>
          </div>
        </div>
      {/if}

      <div class="flex items-center justify-end gap-3">
        <a href={appPath('/rawat-inap')} class="btn-secondary">Batal</a>
        <button type="submit" class="btn-success flex items-center gap-2" disabled={saving || !selectedVisit || !form.bed_id}>
          {#if saving}
            <svg class="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z"></path>
            </svg>
            Memproses Admisi...
          {:else}
            <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75 11.25 15 15 9.75M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z" />
            </svg>
            Konfirmasi Masuk Rawat Inap
          {/if}
        </button>
      </div>
    </form>
  {/if}
</div>

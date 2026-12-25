<script>
  import { onMount } from 'svelte';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate, isIgdClinic, isIgdVisit, filterClinicalPolis } from '$lib/utils/helpers';
  import { STATUS_PERIKSA } from '$lib/utils/constants';
  import QueueBadge from '$lib/components/QueueBadge.svelte';
  import {
    formatQueueSpeechText,
    speakQueueCall,
    canTransitionQueueStatus,
    callQueueNumber,
    updateQueueStatus,
    getSoundPreference,
    setSoundPreference
  } from '$lib/utils/queueService';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  let visits = $state([]);
  let clinics = $state([]);
  let queueByVisitId = $state({});
  let loading = $state(true);
  let search = $state('');
  let filterStatus = $state('all');
  let selectedClinic = $state('all');
  let filterDate = $state(getLocalDateString());
  let copiedId = $state(null);
  let soundEnabled = $state(true);
  let busyQueueId = $state(null);
  let queueError = $state('');

  const QUEUE_STATUS_META = {
    waiting: { label: 'Menunggu', cls: 'bg-amber-100 text-amber-800 border-amber-200' },
    called: { label: 'Dipanggil', cls: 'bg-blue-100 text-blue-800 border-blue-200' },
    in_progress: { label: 'Diperiksa', cls: 'bg-indigo-100 text-indigo-800 border-indigo-200' },
    completed: { label: 'Selesai', cls: 'bg-emerald-100 text-emerald-800 border-emerald-200' },
    cancelled: { label: 'Dilewati', cls: 'bg-gray-100 text-gray-600 border-gray-200' }
  };

  function toggleSound() {
    soundEnabled = setSoundPreference(!soundEnabled);
  }

  function appPath(path) {
    return `${base}${path}`;
  }

  function copyVisitId(e, id) {
    e.stopPropagation();
    navigator.clipboard?.writeText(id);
    copiedId = id;
    setTimeout(() => { copiedId = null; }, 2000);
  }

  let filteredVisits = $derived(
    visits.filter(v => {
      const matchSearch = !search ||
        v.visit_id?.toLowerCase().includes(search.toLowerCase()) ||
        v.queue_number?.toLowerCase().includes(search.toLowerCase()) ||
        v.patients?.full_name?.toLowerCase().includes(search.toLowerCase()) ||
        v.patients?.no_rm?.toLowerCase().includes(search.toLowerCase());

      const matchStatus = filterStatus === 'all' ||
        (filterStatus === 'waiting' && v.status_periksa === '0') ||
        (filterStatus === 'done' && v.status_periksa === '1') ||
        (filterStatus === 'ranap' && v.inpatient_admissions?.length > 0);

      const matchClinic = selectedClinic === 'all' || v.clinic_id === selectedClinic;

      return matchSearch && matchStatus && matchClinic;
    })
  );

  let stats = $derived({
    waiting: visits.filter(v => v.status_periksa === '0').length,
    done: visits.filter(v => v.status_periksa === '1').length,
    igd: visits.filter(v => isIgdVisit(v)).length,
    ranap: visits.filter(v => v.inpatient_admissions && v.inpatient_admissions.some(a => a.status === 'admitted')).length,
    total: visits.length
  });

  async function loadData(dateValue = filterDate) {
    loading = true;
    try {
      let visitQuery = supabase
        .from('patient_visitations')
        .select(`
          *,
          patients (patient_id, full_name, no_rm, gender, phone),
          clinics (clinic_id, name, kd_poli_bpjs),
          employees (employee_id, full_name),
          inpatient_admissions (admission_id, status, bed_id)
        `)
        .in('visit_type', ['rawat_jalan', 'igd', 'rawat_inap'])
        .order('visit_date', { ascending: false });

      if (dateValue) {
        const start = new Date(`${dateValue}T00:00:00`).toISOString();
        const end = new Date(`${dateValue}T23:59:59.999`).toISOString();
        visitQuery = visitQuery.gte('visit_date', start).lte('visit_date', end);
      } else {
        visitQuery = visitQuery.limit(200);
      }

      const [visitRes, clinicRes] = await Promise.all([
        visitQuery,
        supabase
          .from('clinics')
          .select('*')
          .eq('is_active', true)
          .order('name')
      ]);

      if (visitRes.error) throw visitRes.error;
      if (clinicRes.error) throw clinicRes.error;

      visits = visitRes.data || [];
      clinics = filterClinicalPolis(clinicRes.data || []);

      const visitIds = visits.map((v) => v.visit_id).filter(Boolean);
      const nextQueueMap = {};
      if (visitIds.length > 0) {
        const { data: queueData, error: queueErr } = await supabase
          .from('queue_numbers')
          .select('id, visit_id, queue_number, status, called_at, completed_at')
          .in('visit_id', visitIds);
        if (!queueErr && queueData) {
          for (const q of queueData) {
            if (q.visit_id) nextQueueMap[q.visit_id] = q;
          }
        }
      }
      queueByVisitId = nextQueueMap;
    } catch (e) {
      console.error('Gagal memuat data rawat jalan:', e);
    } finally {
      loading = false;
    }
  }

  async function handleCallQueue(e, visit, queueItem) {
    e.stopPropagation();
    if (!queueItem || busyQueueId === queueItem.id) return;
    busyQueueId = queueItem.id;
    queueError = '';
    try {
      const { queue: updatedQueue, call_times } = await callQueueNumber(supabase, queueItem);
      queueByVisitId = { ...queueByVisitId, [visit.visit_id]: updatedQueue };
      if (call_times !== null) {
        visits = visits.map((v) =>
          v.visit_id === visit.visit_id ? { ...v, call_times } : v
        );
      }
      const speechText = formatQueueSpeechText(
        updatedQueue.queue_number || visit.queue_number,
        visit.patients?.full_name,
        visit.clinics?.name
      );
      speakQueueCall(speechText, { enabled: soundEnabled });
    } catch (err) {
      console.error('Gagal memanggil antrian:', err);
      queueError = err?.message || 'Gagal memanggil nomor antrian.';
    } finally {
      busyQueueId = null;
    }
  }

  async function handleQueueStatus(e, visit, queueItem, nextStatus) {
    e.stopPropagation();
    if (!queueItem || busyQueueId === queueItem.id) return;
    if (!canTransitionQueueStatus(queueItem.status || 'waiting', nextStatus)) return;
    busyQueueId = queueItem.id;
    queueError = '';
    try {
      const updatedQueue = await updateQueueStatus(supabase, queueItem, nextStatus);
      queueByVisitId = { ...queueByVisitId, [visit.visit_id]: updatedQueue };
    } catch (err) {
      console.error('Gagal mengubah status antrian:', err);
      queueError = err?.message || 'Gagal mengubah status antrian.';
    } finally {
      busyQueueId = null;
    }
  }

  function goToDetail(visitId) {
    goto(appPath(`/rawat-jalan/${visitId}`));
  }

  function goToAdmit(e, visitId) {
    e.stopPropagation();
    goto(appPath(`/rawat-inap/admit?visit_id=${visitId}`));
  }

  $effect(() => {
    const currentDate = filterDate;
    loadData(currentDate);
  });

  onMount(() => {
    soundEnabled = getSoundPreference();

    const channel = supabase
      .channel('rawat-jalan-queue-changes')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'queue_numbers' },
        (payload) => {
          const record = payload.new || payload.old;
          if (payload.eventType === 'DELETE' && record?.visit_id) {
            const next = { ...queueByVisitId };
            delete next[record.visit_id];
            queueByVisitId = next;
          } else if (record?.visit_id) {
            if (visits.some((v) => v.visit_id === record.visit_id)) {
              queueByVisitId = { ...queueByVisitId, [record.visit_id]: record };
            } else {
              loadData(filterDate);
            }
          }
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  });
</script>

<svelte:head>
  <title>Rawat Jalan / IGD - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <!-- Header -->
  <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
    <div>
      <div class="flex items-center gap-2">
        <h1 class="text-2xl font-bold text-gray-900">Rawat Jalan / IGD</h1>
        <span class="px-2.5 py-0.5 rounded-full text-xs font-semibold bg-emerald-100 text-emerald-800">
          Poros Transaksi Pasien
        </span>
      </div>
      <p class="text-sm text-gray-500 mt-1">Daftar pelayanan poli rawat jalan & instalasi gawat darurat (IGD) hari ini</p>
    </div>
    <div class="flex flex-wrap items-center gap-2">
      <button
        type="button"
        onclick={toggleSound}
        class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm font-medium border transition-colors
          {soundEnabled
            ? 'bg-emerald-50 text-emerald-700 border-emerald-200 hover:bg-emerald-100'
            : 'bg-gray-100 text-gray-600 border-gray-200 hover:bg-gray-200'}"
        title="Aktifkan/Matikan suara panggilan antrian"
      >
        {#if soundEnabled}
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M19.114 5.636a9 9 0 0 1 0 12.728M16.463 8.288a5.25 5.25 0 0 1 0 7.424M6.75 8.25l4.72-4.72a.75.75 0 0 1 1.28.53v15.88a.75.75 0 0 1-1.28.53l-4.72-4.72H4.51c-.88 0-1.704-.507-1.938-1.354A9.009 9.009 0 0 1 2.25 12c0-.83.112-1.633.322-2.396C2.806 8.756 3.63 8.25 4.51 8.25H6.75Z" />
          </svg>
          Suara ON
        {:else}
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M17.25 9.75 19.5 12m0 0 2.25 2.25M19.5 12l2.25-2.25M19.5 12l-2.25 2.25m-10.5-6 4.72-4.72a.75.75 0 0 1 1.28.53v15.88a.75.75 0 0 1-1.28.53l-4.72-4.72H4.51c-.88 0-1.704-.507-1.938-1.354A9.009 9.009 0 0 1 2.25 12c0-.83.112-1.633.322-2.396C2.806 8.756 3.63 8.25 4.51 8.25H6.75Z" />
          </svg>
          Suara OFF
        {/if}
      </button>
      <a
        href={appPath('/antrian')}
        target="_blank"
        rel="noopener noreferrer"
        class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm font-medium bg-blue-50 text-blue-700 border border-blue-200 hover:bg-blue-100 transition-colors"
        title="Buka Layar TV Antrian di tab baru"
      >
        <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M6 20.25h12m-7.5-3v3m3-3v3m-10.125-3h17.25c.621 0 1.125-.504 1.125-1.125V4.875c0-.621-.504-1.125-1.125-1.125H3.375c-.621 0-1.125.504-1.125 1.125v11.25c0 .621.504 1.125 1.125 1.125Z" />
        </svg>
        Layar TV Antrian
      </a>
      <div class="flex items-center gap-2 px-3 py-1.5 bg-red-50 border border-red-200 rounded-lg" title="Kunjungan IGD">
        <div class="w-2 h-2 bg-red-500 rounded-full animate-ping"></div>
        <span class="text-sm font-medium text-red-700">{stats.igd} IGD</span>
      </div>
      <div class="flex items-center gap-2 px-3 py-1.5 bg-amber-50 border border-amber-200 rounded-lg">
        <div class="w-2 h-2 bg-amber-500 rounded-full"></div>
        <span class="text-sm font-medium text-amber-700">{stats.waiting} Antre</span>
      </div>
      <div class="flex items-center gap-2 px-3 py-1.5 bg-emerald-50 border border-emerald-200 rounded-lg">
        <div class="w-2 h-2 bg-emerald-500 rounded-full"></div>
        <span class="text-sm font-medium text-emerald-700">{stats.done} Diperiksa</span>
      </div>
      <div class="flex items-center gap-2 px-3 py-1.5 bg-purple-50 border border-purple-200 rounded-lg" title="Masuk Rawat Inap">
        <div class="w-2 h-2 bg-purple-500 rounded-full"></div>
        <span class="text-sm font-medium text-purple-700">{stats.ranap} Dirawat Inap</span>
      </div>
    </div>
  </div>

  <!-- Filter Poli Tabs (Di dalam rawat jalan terdapat poli-polinya & IGD bagian poli) -->
  <div class="flex items-center gap-2 overflow-x-auto pb-2 scrollbar-thin">
    <button
      type="button"
      class="px-3.5 py-1.5 rounded-lg text-xs font-medium whitespace-nowrap transition-colors border
        {selectedClinic === 'all'
          ? 'bg-emerald-600 text-white border-emerald-600 shadow-sm'
          : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
      onclick={() => selectedClinic = 'all'}
    >
      Semua Poli ({visits.length})
    </button>
    {#each clinics as clinic}
      {@const countInClinic = visits.filter(v => v.clinic_id === clinic.clinic_id).length}
      {@const clinicIsIgd = isIgdClinic(clinic)}
      <button
        type="button"
        class="px-3.5 py-1.5 rounded-lg text-xs font-medium whitespace-nowrap transition-colors border flex items-center gap-1.5
          {selectedClinic === clinic.clinic_id
            ? (clinicIsIgd ? 'bg-red-600 text-white border-red-600 shadow-sm' : 'bg-emerald-600 text-white border-emerald-600 shadow-sm')
            : (clinicIsIgd ? 'bg-red-50 text-red-700 border-red-200 hover:bg-red-100' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50')}"
        onclick={() => selectedClinic = clinic.clinic_id}
      >
        {#if clinicIsIgd}
          <span class="w-2 h-2 rounded-full bg-red-400"></span>
        {/if}
        {clinic.name}
        {#if countInClinic > 0}
          <span class="px-1.5 py-0.2 rounded-full text-[10px] {selectedClinic === clinic.clinic_id ? 'bg-white/20' : 'bg-gray-100'}">
            {countInClinic}
          </span>
        {/if}
      </button>
    {/each}
  </div>

  {#if queueError}
    <div class="flex items-center justify-between gap-2 px-4 py-2.5 rounded-lg bg-red-50 border border-red-200 text-sm text-red-700">
      <span>{queueError}</span>
      <button type="button" class="text-red-500 hover:text-red-700 font-semibold" onclick={() => queueError = ''}>✕</button>
    </div>
  {/if}

  <div class="card">
    <div class="flex flex-col lg:flex-row gap-3 mb-6">
      <div class="flex-1 relative">
        <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
        </svg>
        <input
          type="text"
          bind:value={search}
          placeholder="Cari ID Rawat Jalan (vst-...), No Antrian, No RM, atau Nama Pasien..."
          class="input-field pl-10"
        />
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <input
          type="date"
          bind:value={filterDate}
          aria-label="Filter tanggal"
          class="input-field w-full sm:w-44"
        />
        <button
          type="button"
          onclick={() => (filterDate = getLocalDateString())}
          class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {filterDate === getLocalDateString() ? 'bg-emerald-600 text-white border-emerald-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
        >
          Hari Ini
        </button>
        <button
          type="button"
          onclick={() => (filterDate = '')}
          class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {!filterDate ? 'bg-emerald-600 text-white border-emerald-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
        >
          Semua
        </button>
        <select bind:value={filterStatus} class="select-field sm:w-48">
          <option value="all">Semua Status</option>
          <option value="waiting">Menunggu Periksa</option>
          <option value="done">Selesai Periksa</option>
          <option value="ranap">Pindah Rawat Inap</option>
        </select>
      </div>
    </div>

    {#if loading}
      <div class="flex items-center justify-center h-64">
        <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
      </div>
    {:else if filteredVisits.length === 0}
      <div class="text-center py-12 text-gray-400">
        <svg class="w-12 h-12 mx-auto mb-3 text-gray-300" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1">
          <path stroke-linecap="round" stroke-linejoin="round" d="M20.25 7.5l-.625 10.632a2.25 2.25 0 01-2.247 2.118H6.622a2.25 2.25 0 01-2.247-2.118L3.75 7.5M10 11.25h4M3.375 7.5h17.25c.621 0 1.125-.504 1.125-1.125v-1.5c0-.621-.504-1.125-1.125-1.125H3.375c-.621 0-1.125.504-1.125 1.125v1.5c0 .621.504 1.125 1.125 1.125z" />
        </svg>
        <p class="font-medium">Tidak ada kunjungan ditemukan</p>
        <p class="text-sm mt-1">Belum ada data kunjungan hari ini pada poli yang dipilih.</p>
      </div>
    {:else}
      <div class="overflow-x-auto">
        <table class="w-full">
          <thead>
            <tr>
              <th class="table-header px-4 py-3 text-left">ID Rawat Jalan</th>
              <th class="table-header px-4 py-3 text-left">No. Antrian</th>
              <th class="table-header px-4 py-3 text-left">No RM</th>
              <th class="table-header px-4 py-3 text-left">Nama Pasien</th>
              <th class="table-header px-4 py-3 text-left">Poli / Unit</th>
              <th class="table-header px-4 py-3 text-left">Dokter</th>
              <th class="table-header px-4 py-3 text-left">Jam Datang</th>
              <th class="table-header px-4 py-3 text-left">Antrian</th>
              <th class="table-header px-4 py-3 text-left">Status</th>
              <th class="table-header px-4 py-3 text-center">Aksi / Alur</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredVisits as visit}
              {@const isIgd = isIgdVisit(visit)}
              {@const activeAdmission = visit.inpatient_admissions?.find(a => a.status === 'admitted')}
              {@const dischargedAdmission = visit.inpatient_admissions?.find(a => a.status === 'discharged')}
              {@const latestAdmission = activeAdmission || dischargedAdmission || visit.inpatient_admissions?.[0]}
              {@const isRanapLocked = Boolean(latestAdmission) || visit.status_keluar === '1'}
              {@const queueItem = queueByVisitId[visit.visit_id]}
              {@const qStatus = queueItem?.status || 'waiting'}
              {@const qMeta = QUEUE_STATUS_META[qStatus] || QUEUE_STATUS_META.waiting}
              <tr
                class="hover:bg-gray-50 cursor-pointer transition-colors"
                onclick={() => goToDetail(visit.visit_id)}
              >
                <td class="table-cell">
                  <div class="flex items-center gap-1.5">
                    <span class="font-mono text-xs font-semibold px-2 py-1 rounded bg-slate-100 text-slate-800 border border-slate-200">
                      {visit.visit_id}
                    </span>
                    <button
                      type="button"
                      class="text-gray-400 hover:text-emerald-600 transition-colors p-1"
                      title="Salin ID Rawat Jalan"
                      onclick={(e) => copyVisitId(e, visit.visit_id)}
                    >
                      {#if copiedId === visit.visit_id}
                        <svg class="w-3.5 h-3.5 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                          <path stroke-linecap="round" stroke-linejoin="round" d="m4.5 12.75 6 6 9-13.5" />
                        </svg>
                      {:else}
                        <svg class="w-3.5 h-3.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                          <path stroke-linecap="round" stroke-linejoin="round" d="M15.666 3.888A2.25 2.25 0 0 0 13.5 2.25h-3c-1.03 0-1.9.693-2.166 1.638m7.332 0c.055.194.084.4.084.612v0a.75.75 0 0 1-.75.75H9a.75.75 0 0 1-.75-.75v0c0-.212.03-.418.084-.612m7.332 0c.646.049 1.288.11 1.927.184 1.1.128 1.907 1.077 1.907 2.185V19.5a2.25 2.25 0 0 1-2.25 2.25H6.75A2.25 2.25 0 0 1 4.5 19.5V6.257c0-1.108.806-2.057 1.907-2.185a48.208 48.208 0 0 1 1.927-.184" />
                        </svg>
                      {/if}
                    </button>
                  </div>
                </td>
                <td class="table-cell">
                  <QueueBadge queueNumber={visit.queue_number} />
                </td>
                <td class="table-cell font-mono text-xs text-gray-600">{visit.patients?.no_rm || '-'}</td>
                <td class="table-cell">
                  <div class="font-medium text-gray-900">{visit.patients?.full_name || '-'}</div>
                  <div class="text-xs text-gray-400">{visit.patients?.gender === 'L' ? 'Laki-laki' : 'Perempuan'}</div>
                </td>
                <td class="table-cell">
                  {#if isIgd}
                    <span class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-semibold bg-red-100 text-red-700 border border-red-200">
                      <span class="w-1.5 h-1.5 bg-red-600 rounded-full animate-pulse"></span>
                      IGD
                    </span>
                  {:else}
                    <span class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-medium bg-purple-50 text-purple-700 border border-purple-200">
                      <span class="w-1.5 h-1.5 bg-purple-500 rounded-full"></span>
                      {visit.clinics?.name || '-'}
                    </span>
                  {/if}
                </td>
                <td class="table-cell text-sm text-gray-700">{visit.employees?.full_name || '-'}</td>
                <td class="table-cell text-gray-500 text-xs">{formatDate(visit.visit_date)}</td>
                <td class="table-cell" onclick={(e) => e.stopPropagation()}>
                  {#if queueItem}
                    <div class="flex flex-col gap-1.5 items-start">
                      <div class="flex items-center gap-1.5">
                        <span class="font-mono text-xs font-bold text-gray-800">
                          {queueItem.queue_number || visit.queue_number || '-'}
                        </span>
                        <span class="inline-flex items-center px-2 py-0.5 rounded-full text-[11px] font-medium border {qMeta.cls}">
                          {qMeta.label}
                        </span>
                        {#if qStatus === 'called' && (visit.call_times || 0) > 0}
                          <span class="inline-flex items-center px-1.5 py-0.5 rounded-full text-[10px] font-semibold bg-blue-600 text-white">
                            {visit.call_times}x
                          </span>
                        {/if}
                      </div>
                      <div class="flex flex-wrap items-center gap-1">
                        {#if qStatus === 'waiting'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleCallQueue(e, visit, queueItem)}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-blue-600 hover:bg-blue-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Panggil
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleQueueStatus(e, visit, queueItem, 'cancelled')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-gray-100 hover:bg-gray-200 text-gray-700 border border-gray-200 disabled:opacity-50 transition-colors"
                          >
                            Lewati
                          </button>
                        {:else if qStatus === 'called'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleCallQueue(e, visit, queueItem)}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-blue-600 hover:bg-blue-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Panggil Ulang
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleQueueStatus(e, visit, queueItem, 'in_progress')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-indigo-600 hover:bg-indigo-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Mulai Periksa
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleQueueStatus(e, visit, queueItem, 'cancelled')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-gray-100 hover:bg-gray-200 text-gray-700 border border-gray-200 disabled:opacity-50 transition-colors"
                          >
                            Lewati
                          </button>
                        {:else if qStatus === 'in_progress'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleQueueStatus(e, visit, queueItem, 'completed')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-emerald-600 hover:bg-emerald-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Selesai
                          </button>
                        {:else if qStatus === 'cancelled'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={(e) => handleQueueStatus(e, visit, queueItem, 'waiting')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-amber-50 hover:bg-amber-100 text-amber-800 border border-amber-200 disabled:opacity-50 transition-colors"
                          >
                            Kembalikan
                          </button>
                        {/if}
                      </div>
                    </div>
                  {:else}
                    <span class="text-xs text-gray-400">-</span>
                  {/if}
                </td>
                <td class="table-cell">
                  <div class="flex flex-col gap-1 items-start">
                    {#if visit.status_periksa === '1'}
                      <span class="badge badge-success">Selesai Periksa</span>
                    {:else}
                      <span class="badge badge-warning">Menunggu</span>
                    {/if}
                    {#if activeAdmission}
                      <span class="badge badge-purple text-[10px] bg-purple-100 text-purple-800">
                        Dirawat Inap
                      </span>
                    {:else if dischargedAdmission || visit.status_keluar === '1'}
                      <span class="badge badge-gray text-[10px]">
                        Pulang Ranap
                      </span>
                    {/if}
                  </div>
                </td>
                <td class="table-cell text-center" onclick={(e) => e.stopPropagation()}>
                  <div class="flex items-center justify-center gap-2">
                    <button
                      type="button"
                      class="btn-secondary btn-sm text-xs py-1 px-2.5"
                      onclick={() => goToDetail(visit.visit_id)}
                      title={isRanapLocked ? 'Lihat riwayat rawat jalan (terkunci)' : 'Buka workstation rawat jalan'}
                    >
                      {isRanapLocked ? 'Lihat' : 'Pemeriksaan'}
                    </button>
                    {#if latestAdmission}
                      <a
                        href={appPath(`/rawat-inap/${latestAdmission.admission_id}`)}
                        class="btn-secondary btn-sm text-xs py-1 px-2.5 bg-purple-50 text-purple-700 border-purple-200 hover:bg-purple-100"
                        title="Lihat Rawat Inap"
                      >
                        Lihat Ranap
                      </a>
                    {:else if !isRanapLocked}
                      <button
                        type="button"
                        class="btn-primary btn-sm text-xs py-1 px-2.5 bg-indigo-600 hover:bg-indigo-700 text-white flex items-center gap-1"
                        onclick={(e) => goToAdmit(e, visit.visit_id)}
                        title="Pindah / Rujuk ke Rawat Inap"
                      >
                        <svg class="w-3.5 h-3.5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                          <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                        </svg>
                        Ke Ranap
                      </button>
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

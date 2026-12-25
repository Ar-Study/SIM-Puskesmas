<script>
  import { onMount } from 'svelte';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate } from '$lib/utils/helpers';
  import { STATUS_PEMBAYARAN, STATUS_PERIKSA } from '$lib/utils/constants';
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
  let queueByVisitId = $state({});
  let loading = $state(true);
  let searchQuery = $state('');
  let filterDate = $state(getLocalDateString());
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

  let filteredVisits = $derived(
    visits.filter((v) => {
      if (!searchQuery.trim()) return true;
      const q = searchQuery.trim().toLowerCase();
      return (
        v.visit_id?.toLowerCase().includes(q) ||
        v.queue_number?.toLowerCase().includes(q) ||
        v.patients?.full_name?.toLowerCase().includes(q) ||
        v.patients?.no_rm?.toLowerCase().includes(q) ||
        v.patients?.nik?.toLowerCase().includes(q)
      );
    })
  );

  function appPath(path) {
    return `${base}${path}`;
  }

  async function fetchVisits() {
    loading = true;
    try {
      let query = supabase
        .from('patient_visitations')
        .select('*, patients(full_name, no_rm, nik), clinics(name, kd_poli_bpjs), employees(full_name)')
        .order('created_at', { ascending: false });

      if (filterDate) {
        const start = new Date(`${filterDate}T00:00:00`).toISOString();
        const end = new Date(`${filterDate}T23:59:59.999`).toISOString();
        query = query.gte('visit_date', start).lte('visit_date', end);
      }

      const { data, error } = await query;
      if (error) throw error;
      visits = data || [];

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
      console.error('Gagal memuat data registrasi:', e);
      visits = [];
      queueByVisitId = {};
    } finally {
      loading = false;
    }
  }

  async function handleCallQueue(visit, queueItem) {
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

  async function handleQueueStatus(visit, queueItem, nextStatus) {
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

  function handleDateChange() {
    fetchVisits();
  }

  function resetDate() {
    filterDate = getLocalDateString();
    fetchVisits();
  }

  onMount(() => {
    soundEnabled = getSoundPreference();
    fetchVisits();

    const channel = supabase
      .channel('registrasi-queue-changes')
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
              fetchVisits();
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
  <title>Registrasi Pasien - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
    <div>
      <h1 class="text-2xl font-bold text-gray-900">Registrasi Pasien</h1>
      <p class="text-sm text-gray-500 mt-1">Daftar kunjungan pasien hari ini</p>
    </div>
    <div class="flex flex-wrap items-center gap-2">
      <button
        type="button"
        onclick={toggleSound}
        class="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg text-sm font-medium border transition-colors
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
        class="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg text-sm font-medium bg-blue-50 text-blue-700 border border-blue-200 hover:bg-blue-100 transition-colors"
        title="Buka Layar TV Antrian di tab baru"
      >
        <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M6 20.25h12m-7.5-3v3m3-3v3m-10.125-3h17.25c.621 0 1.125-.504 1.125-1.125V4.875c0-.621-.504-1.125-1.125-1.125H3.375c-.621 0-1.125.504-1.125 1.125v11.25c0 .621.504 1.125 1.125 1.125Z" />
        </svg>
        Layar TV Antrian
      </a>
      <a
        href={appPath('/registrasi/tambah')}
        class="btn-success flex items-center gap-2 w-fit"
      >
        <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
        </svg>
        Registrasi Baru
      </a>
    </div>
  </div>

  {#if queueError}
    <div class="flex items-center justify-between gap-2 px-4 py-2.5 rounded-lg bg-red-50 border border-red-200 text-sm text-red-700">
      <span>{queueError}</span>
      <button type="button" class="text-red-500 hover:text-red-700 font-semibold" onclick={() => queueError = ''}>✕</button>
    </div>
  {/if}

  <div class="card">
    <div class="flex flex-col sm:flex-row gap-4">
      <div class="flex-1">
        <label for="search" class="label">Cari Pasien</label>
        <div class="relative">
          <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="m21 21-5.197-5.197m0 0A7.5 7.5 0 1 0 5.196 5.196a7.5 7.5 0 0 0 10.607 10.607Z" />
          </svg>
          <input
            id="search"
            type="text"
            bind:value={searchQuery}
            placeholder="Cari ID Rawat Jalan (vst-...), No Antrian, NIK, No RM, atau nama..."
            class="input-field pl-10 font-mono text-sm"
          />
        </div>
      </div>
      <div class="sm:w-48">
        <label for="filter-date" class="label">Tanggal</label>
        <input
          id="filter-date"
          type="date"
          bind:value={filterDate}
          onchange={handleDateChange}
          class="input-field"
        />
      </div>
      <div class="flex items-end">
        <button
          class="btn-secondary flex items-center gap-2"
          onclick={resetDate}
        >
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M16.023 9.348h4.992v-.001M2.985 19.644v-4.992m0 0h4.992m-4.993 0 3.181 3.183a8.25 8.25 0 0 0 13.803-3.7M4.031 9.865a8.25 8.25 0 0 1 13.803-3.7l3.181 3.182" />
          </svg>
          Hari Ini
        </button>
      </div>
    </div>
  </div>

  {#if loading}
    <div class="flex items-center justify-center h-64">
      <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
    </div>
  {:else if filteredVisits.length === 0}
    <div class="card">
      <div class="text-center py-12">
        <svg class="w-16 h-16 text-gray-300 mx-auto mb-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
          <path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 0 0-3.375-3.375h-1.5A1.125 1.125 0 0 1 13.5 7.125v-1.5a3.375 3.375 0 0 0-3.375-3.375H8.25m0 12.75h7.5m-7.5 3H12M10.5 2.25H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 0 0-9-9Z" />
        </svg>
        <p class="text-gray-500 font-medium">Tidak ada data registrasi</p>
        <p class="text-sm text-gray-400 mt-1">Belum ada kunjungan pada tanggal ini</p>
        <a href={appPath('/registrasi/tambah')} class="btn-success mt-4 inline-flex items-center gap-2">
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
          </svg>
          Registrasi Sekarang
        </a>
      </div>
    </div>
  {:else}
    <div class="card p-0 overflow-hidden">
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
              <th class="table-header px-4 py-3 text-left">Tanggal</th>
              <th class="table-header px-4 py-3 text-left">Antrian</th>
              <th class="table-header px-4 py-3 text-left">Status Bayar</th>
              <th class="table-header px-4 py-3 text-left">Status Periksa</th>
              <th class="table-header px-4 py-3 text-center">Aksi</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredVisits as visit}
              {@const isIgd = visit.clinic_id === 'POL-IGD' || visit.clinics?.kd_poli_bpjs === 'IGD' || visit.visit_type === 'igd'}
              {@const queueItem = queueByVisitId[visit.visit_id]}
              {@const qStatus = queueItem?.status || 'waiting'}
              {@const qMeta = QUEUE_STATUS_META[qStatus] || QUEUE_STATUS_META.waiting}
              <tr class="hover:bg-gray-50 transition-colors">
                <td class="table-cell">
                  <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                    {visit.visit_id}
                  </span>
                </td>
                <td class="table-cell">
                  <QueueBadge queueNumber={visit.queue_number} />
                </td>
                <td class="table-cell font-mono text-xs">{visit.patients?.no_rm || '-'}</td>
                <td class="table-cell font-medium">{visit.patients?.full_name || '-'}</td>
                <td class="table-cell">
                  {#if isIgd}
                    <span class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-semibold bg-red-100 text-red-700 border border-red-200">
                      <span class="w-1.5 h-1.5 bg-red-600 rounded-full animate-pulse"></span>
                      IGD
                    </span>
                  {:else}
                    <span class="badge badge-info">{visit.clinics?.name || '-'}</span>
                  {/if}
                </td>
                <td class="table-cell">{visit.employees?.full_name || '-'}</td>
                <td class="table-cell text-xs">{formatDate(visit.visit_date)}</td>
                <td class="table-cell">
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
                            onclick={() => handleCallQueue(visit, queueItem)}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-blue-600 hover:bg-blue-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Panggil
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleQueueStatus(visit, queueItem, 'cancelled')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-gray-100 hover:bg-gray-200 text-gray-700 border border-gray-200 disabled:opacity-50 transition-colors"
                          >
                            Lewati
                          </button>
                        {:else if qStatus === 'called'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleCallQueue(visit, queueItem)}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-blue-600 hover:bg-blue-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Panggil Ulang
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleQueueStatus(visit, queueItem, 'in_progress')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-indigo-600 hover:bg-indigo-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Mulai Periksa
                          </button>
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleQueueStatus(visit, queueItem, 'cancelled')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-gray-100 hover:bg-gray-200 text-gray-700 border border-gray-200 disabled:opacity-50 transition-colors"
                          >
                            Lewati
                          </button>
                        {:else if qStatus === 'in_progress'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleQueueStatus(visit, queueItem, 'completed')}
                            class="px-2 py-0.5 rounded text-[11px] font-medium bg-emerald-600 hover:bg-emerald-700 text-white disabled:opacity-50 transition-colors"
                          >
                            Selesai
                          </button>
                        {:else if qStatus === 'cancelled'}
                          <button
                            type="button"
                            disabled={busyQueueId === queueItem.id}
                            onclick={() => handleQueueStatus(visit, queueItem, 'waiting')}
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
                  {#if visit.status_pembayaran === '1'}
                    <span class="badge badge-success">Sudah Bayar</span>
                  {:else if visit.status_pembayaran === '2'}
                    <span class="badge badge-info">Gratis</span>
                  {:else}
                    <span class="badge badge-warning">Belum Bayar</span>
                  {/if}
                </td>
                <td class="table-cell">
                  {#if visit.status_periksa === '1'}
                    <span class="badge badge-success">Selesai</span>
                  {:else}
                    <span class="badge badge-warning">Menunggu</span>
                  {/if}
                </td>
                <td class="table-cell text-center">
                  <a
                    href={appPath(`/registrasi/${visit.visit_id}`)}
                    class="inline-flex items-center gap-1 text-sm text-primary-600 hover:text-primary-800 font-medium transition-colors"
                  >
                    <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="M2.036 12.322a1.012 1.012 0 0 1 0-.639C3.423 7.51 7.36 4.5 12 4.5c4.638 0 8.573 3.007 9.963 7.178.07.207.07.431 0 .639C20.577 16.49 16.64 19.5 12 19.5c-4.638 0-8.573-3.007-9.963-7.178Z" />
                      <path stroke-linecap="round" stroke-linejoin="round" d="M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z" />
                    </svg>
                    Detail
                  </a>
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    </div>
  {/if}
</div>

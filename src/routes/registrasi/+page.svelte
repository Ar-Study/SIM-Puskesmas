<script>
  import { onMount } from 'svelte';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate } from '$lib/utils/helpers';
  import { STATUS_PEMBAYARAN, STATUS_PERIKSA } from '$lib/utils/constants';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  let visits = $state([]);
  let loading = $state(true);
  let searchQuery = $state('');
  let filterDate = $state(getLocalDateString());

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
    } catch (e) {
      console.error('Gagal memuat data registrasi:', e);
      visits = [];
    } finally {
      loading = false;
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
    fetchVisits();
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
              <th class="table-header px-4 py-3 text-left">Status Bayar</th>
              <th class="table-header px-4 py-3 text-left">Status Periksa</th>
              <th class="table-header px-4 py-3 text-center">Aksi</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredVisits as visit}
              {@const isIgd = visit.clinic_id === 'POL-IGD' || visit.clinics?.kd_poli_bpjs === 'IGD' || visit.visit_type === 'igd'}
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

<script>
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate, formatCurrency } from '$lib/utils/helpers';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  let invoices = $state([]);
  let loading = $state(true);
  let search = $state('');
  let filterStatus = $state('all');
  let filterDate = $state('');

  function appPath(path) {
    return `${base}${path}`;
  }

  let filteredInvoices = $derived(
    invoices.filter(inv => {
      const matchSearch = !search ||
        inv.visit_id?.toLowerCase().includes(search.toLowerCase()) ||
        inv.invoice_id?.toLowerCase().includes(search.toLowerCase()) ||
        inv.patient_visitations?.queue_number?.toLowerCase().includes(search.toLowerCase()) ||
        inv.patient_visitations?.patients?.full_name?.toLowerCase().includes(search.toLowerCase()) ||
        inv.patient_visitations?.patients?.no_rm?.toLowerCase().includes(search.toLowerCase());
      const matchStatus = filterStatus === 'all' ||
        (filterStatus === 'unpaid' && inv.status === 'unpaid') ||
        (filterStatus === 'paid' && inv.status === 'paid');
      return matchSearch && matchStatus;
    })
  );

  let stats = $derived({
    unpaid: invoices.filter(i => i.status === 'unpaid').length,
    paid: invoices.filter(i => i.status === 'paid').length,
    totalUnpaid: invoices.filter(i => i.status === 'unpaid').reduce((s, i) => s + (i.net_amount || 0), 0),
    totalPaid: invoices.filter(i => i.status === 'paid').reduce((s, i) => s + (i.net_amount || 0), 0)
  });

  async function loadInvoices(dateValue = filterDate) {
    loading = true;
    try {
      let query = supabase
        .from('billing_invoices')
        .select(`
          *,
          patient_visitations (
            visit_id,
            queue_number,
            kd_poli_bpjs,
            kode_antrean,
            patients (full_name, no_rm, insurance_number),
            clinics (name)
          )
        `)
        .order('created_at', { ascending: false });

      if (dateValue) {
        const start = new Date(`${dateValue}T00:00:00`).toISOString();
        const end = new Date(`${dateValue}T23:59:59.999`).toISOString();
        query = query.gte('created_at', start).lte('created_at', end);
      } else {
        query = query.limit(200);
      }

      const { data, error } = await query;

      if (error) throw error;
      invoices = data || [];
    } catch (e) {
      console.error('Gagal memuat data:', e);
    } finally {
      loading = false;
    }
  }

  function goToDetail(visitId) {
    goto(appPath(`/kasir/${visitId}`));
  }

  $effect(() => {
    const currentDate = filterDate;
    loadInvoices(currentDate);
  });
</script>

<svelte:head>
  <title>Kasir / Billing - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
    <div>
      <h1 class="text-2xl font-bold text-gray-900">Kasir / Billing</h1>
      <p class="text-sm text-gray-500 mt-1">Kelola tagihan dan pembayaran pasien</p>
    </div>
    <div class="flex items-center gap-2">
      <div class="px-3 py-1.5 bg-amber-50 border border-amber-200 rounded-lg">
        <span class="text-sm font-medium text-amber-700">{stats.unpaid} Belum Bayar ({formatCurrency(stats.totalUnpaid)})</span>
      </div>
    </div>
  </div>

  <div class="card">
    <div class="flex flex-col lg:flex-row gap-3 mb-6">
      <div class="flex-1 relative">
        <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
        </svg>
        <input
          type="text"
          bind:value={search}
          placeholder="Cari ID Rawat Jalan (vst-...), No Antrian, No Invoice, RM, atau nama..."
          class="input-field pl-10 font-mono text-sm"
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
        <select bind:value={filterStatus} class="select-field sm:w-44">
          <option value="all">Semua Status</option>
          <option value="unpaid">Belum Bayar</option>
          <option value="paid">Sudah Bayar</option>
        </select>
      </div>
    </div>

    {#if loading}
      <div class="flex items-center justify-center h-64">
        <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
      </div>
    {:else if filteredInvoices.length === 0}
      <div class="text-center py-12 text-gray-400">
        <svg class="w-12 h-12 mx-auto mb-3 text-gray-300" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1">
          <path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 00-3.375-3.375h-1.5A1.125 1.125 0 0113.5 7.125v-1.5a3.375 3.375 0 00-3.375-3.375H8.25m3.75 9v6m3-3H9m1.5-12H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 00-9-9z" />
        </svg>
        <p class="font-medium">Tidak ada tagihan ditemukan</p>
      </div>
    {:else}
      <div class="overflow-x-auto">
        <table class="w-full">
          <thead>
              <tr>
                <th class="table-header px-4 py-3 text-left">ID Rawat Jalan</th>
                <th class="table-header px-4 py-3 text-left">No. Antrian</th>
                <th class="table-header px-4 py-3 text-left">Invoice</th>
                <th class="table-header px-4 py-3 text-left">No RM</th>
                <th class="table-header px-4 py-3 text-left">Pasien</th>
                <th class="table-header px-4 py-3 text-left">Poli</th>
                <th class="table-header px-4 py-3 text-left">Kode BPJS</th>
                <th class="table-header px-4 py-3 text-left">No BPJS</th>
                <th class="table-header px-4 py-3 text-left">Total</th>
                <th class="table-header px-4 py-3 text-left">Status</th>
                <th class="table-header px-4 py-3 text-left">Aksi</th>
              </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredInvoices as inv}
              <tr class="hover:bg-gray-50">
                <td class="table-cell">
                  <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                    {inv.visit_id}
                  </span>
                </td>
                <td class="table-cell">
                  <QueueBadge queueNumber={inv.patient_visitations?.queue_number} />
                </td>
                <td class="table-cell font-mono text-xs text-gray-600">{inv.invoice_id}</td>
                <td class="table-cell font-mono text-xs">{inv.patient_visitations?.patients?.no_rm || '-'}</td>
                <td class="table-cell font-medium">{inv.patient_visitations?.patients?.full_name || '-'}</td>
                <td class="table-cell">{inv.patient_visitations?.clinics?.name || '-'}</td>
                <td class="table-cell font-mono text-xs">{inv.patient_visitations?.kd_poli_bpjs || '-'}</td>
                <td class="table-cell font-mono text-xs">{inv.patient_visitations?.patients?.insurance_number || '-'}</td>
                <td class="table-cell font-semibold">{formatCurrency(inv.net_amount)}</td>
                <td class="table-cell">
                  {#if inv.status === 'paid'}
                    <span class="badge badge-success">Lunas</span>
                  {:else if inv.status === 'partial'}
                    <span class="badge badge-info">Sebagian</span>
                  {:else}
                    <span class="badge badge-warning">Belum Bayar</span>
                  {/if}
                </td>
                <td class="table-cell">
                  <button
                    onclick={() => goToDetail(inv.visit_id)}
                    class="text-sm font-medium text-emerald-600 hover:text-emerald-700 transition-colors"
                  >
                    {inv.status === 'paid' ? 'Lihat' : 'Bayar'}
                  </button>
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {/if}
  </div>
</div>

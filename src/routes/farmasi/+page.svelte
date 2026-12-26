<script>
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate, formatCurrency } from '$lib/utils/helpers';
  import { DRUG_FUNDING_SOURCES } from '$lib/utils/constants';
  import { calculateLplpoRows, buildLplpoCsv } from '$lib/utils/lplpoCalculator';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  function getDefaultMonthRange() {
    const now = new Date();
    const y = now.getFullYear();
    const m = String(now.getMonth() + 1).padStart(2, '0');
    const lastDay = new Date(y, now.getMonth() + 1, 0).getDate();
    return {
      month: `${y}-${m}`,
      start: `${y}-${m}-01`,
      end: `${y}-${m}-${String(lastDay).padStart(2, '0')}`
    };
  }

  const defaultRange = getDefaultMonthRange();

  let prescriptions = $state([]);
  let drugs = $state([]);
  let drugCatalogs = $state([]);
  let drugBatches = $state([]);
  let stockLogs = $state([]);
  let loading = $state(true);
  let saving = $state(false);
  let activeTab = $state('prescriptions');
  let searchDrug = $state('');
  let searchPrescription = $state('');
  let filterDate = $state('');
  let feedbackMsg = $state('');
  let modalError = $state('');

  // LPLPO state
  let lplpoMonth = $state(defaultRange.month);
  let lplpoStart = $state(defaultRange.start);
  let lplpoEnd = $state(defaultRange.end);
  let lplpoLogs = $state([]);
  let lplpoLoading = $state(false);
  let lplpoSearch = $state('');

  let showStockModal = $state(false);
  let stockForm = $state({
    drug_id: '',
    change_type: 'in',
    quantity: 0,
    batch_number: '',
    expiry_date: '',
    funding_source: 'BLUD',
    buy_price: '',
    reference: '',
    notes: ''
  });

  let showCatalogModal = $state(false);
  let catalogForm = $state({
    catalog_id: '',
    buy_price: 0,
    sell_price: 0,
    initial_stock: 0,
    min_stock: 10,
    funding_source: 'BLUD',
    batch_number: '',
    expiry_date: ''
  });

  function appPath(path) {
    return `${base}${path}`;
  }

  let filteredPrescriptions = $derived(
    prescriptions.filter(p => {
      const q = searchPrescription.toLowerCase();
      const matchSearch = !searchPrescription ||
        p.visit_id?.toLowerCase().includes(q) ||
        p.patient_visitations?.visit_id?.toLowerCase().includes(q) ||
        p.patient_visitations?.queue_number?.toLowerCase().includes(q) ||
        p.patient_visitations?.patients?.full_name?.toLowerCase().includes(q) ||
        p.patient_visitations?.patients?.no_rm?.toLowerCase().includes(q);
      return matchSearch;
    })
  );

  let filteredDrugs = $derived(
    drugs.filter(d => {
      const matchSearch = !searchDrug ||
        d.name?.toLowerCase().includes(searchDrug.toLowerCase()) ||
        d.generic_name?.toLowerCase().includes(searchDrug.toLowerCase());
      return matchSearch;
    })
  );

  let nearExpiryBatches = $derived.by(() => {
    const now = Date.now();
    const limitMs = now + 90 * 24 * 60 * 60 * 1000;
    return (drugBatches || []).filter((b) => {
      if (!b?.expiry_date) return false;
      if (Number(b.qty_remaining ?? 0) <= 0) return false;
      const expMs = Date.parse(b.expiry_date);
      if (Number.isNaN(expMs)) return false;
      return expMs <= limitMs;
    });
  });

  let lplpoRows = $derived(calculateLplpoRows(drugs, lplpoLogs, lplpoStart, lplpoEnd));

  let filteredLplpoRows = $derived(
    lplpoRows.filter((row) => {
      if (!lplpoSearch) return true;
      return row.name?.toLowerCase().includes(lplpoSearch.toLowerCase());
    })
  );

  function handleLplpoMonthChange(monthValue) {
    lplpoMonth = monthValue;
    if (!monthValue || !monthValue.includes('-')) return;
    const [yStr, mStr] = monthValue.split('-');
    const y = Number(yStr);
    const m = Number(mStr);
    if (!y || !m) return;
    const lastDay = new Date(y, m, 0).getDate();
    lplpoStart = `${yStr}-${mStr}-01`;
    lplpoEnd = `${yStr}-${mStr}-${String(lastDay).padStart(2, '0')}`;
  }

  async function loadLplpoLogs(startDate = lplpoStart) {
    lplpoLoading = true;
    try {
      let query = supabase
        .from('drug_stock_logs')
        .select('drug_id, change_type, quantity, created_at')
        .order('created_at', { ascending: false })
        .limit(5000);

      if (startDate) {
        query = query.gte('created_at', `${startDate}T00:00:00.000Z`);
      }

      const { data, error } = await query;
      if (error) throw error;
      lplpoLogs = data || [];
    } catch (e) {
      console.error('Gagal memuat log LPLPO:', e);
    } finally {
      lplpoLoading = false;
    }
  }

  function exportLplpoCsv() {
    const csv = buildLplpoCsv(filteredLplpoRows);
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `LPLPO_${lplpoStart}_${lplpoEnd}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }

  function escapePrintHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function printLplpo() {
    if (typeof window === 'undefined') return;
    const rowsHtml = filteredLplpoRows
      .map(
        (r, i) => `
        <tr>
          <td style="text-align:center">${i + 1}</td>
          <td>${escapePrintHtml(r.name)}</td>
          <td>${escapePrintHtml(r.unit)}</td>
          <td style="text-align:right">${r.stok_awal}</td>
          <td style="text-align:right">${r.penerimaan}</td>
          <td style="text-align:right">${r.persediaan}</td>
          <td style="text-align:right">${r.pemakaian}</td>
          <td style="text-align:right">${r.sisa_stok}</td>
          <td style="text-align:right">${r.stok_optimum}</td>
          <td style="text-align:right;font-weight:bold">${r.permintaan}</td>
        </tr>`
      )
      .join('');

    const html = `<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8" />
  <title>LPLPO ${escapePrintHtml(lplpoStart)} s/d ${escapePrintHtml(lplpoEnd)}</title>
  <style>
    body { font-family: Arial, sans-serif; font-size: 11px; color: #111; padding: 16px; }
    h2 { margin: 0 0 4px; font-size: 15px; }
    p { margin: 0 0 12px; color: #444; }
    table { width: 100%; border-collapse: collapse; }
    th, td { border: 1px solid #333; padding: 4px 6px; }
    th { background: #f3f4f6; }
  </style>
</head>
<body>
  <h2>LAPORAN PEMAKAIAN DAN LEMBAR PERMINTAAN OBAT (LPLPO)</h2>
  <p>Periode: ${escapePrintHtml(lplpoStart)} s/d ${escapePrintHtml(lplpoEnd)}</p>
  <table>
    <thead>
      <tr>
        <th>No</th>
        <th>Nama Obat</th>
        <th>Satuan</th>
        <th>Stok Awal</th>
        <th>Penerimaan</th>
        <th>Persediaan</th>
        <th>Pemakaian</th>
        <th>Sisa Stok</th>
        <th>Stok Optimum</th>
        <th>Permintaan</th>
      </tr>
    </thead>
    <tbody>${rowsHtml}</tbody>
  </table>
</body>
</html>`;

    const win = window.open('', '_blank', 'width=960,height=700');
    if (!win) {
      alert('Popup diblokir oleh browser. Izinkan popup untuk mencetak LPLPO.');
      return;
    }
    win.document.open();
    win.document.write(html);
    win.document.close();
    win.focus();
    setTimeout(() => win.print(), 250);
  }

  async function fetchAllActive(table, orderCol = 'name') {
    const out = [];
    for (let from = 0; from < 10000; from += 1000) {
      const { data, error } = await supabase
        .from(table)
        .select('*')
        .eq('is_active', true)
        .order(orderCol)
        .range(from, from + 999);
      if (error) throw error;
      if (!data || data.length === 0) break;
      out.push(...data);
      if (data.length < 1000) break;
    }
    return out;
  }

  async function loadData(dateValue = filterDate) {
    loading = true;
    try {
      let prescQuery = supabase
        .from('prescriptions')
        .select(`
          *,
          patient_visitations (
            visit_id,
            queue_number,
            patients (full_name, no_rm),
            clinics (name)
          ),
          employees (full_name),
          prescription_items (
            *,
            drugs (name, generic_name, unit, stock)
          )
        `)
        .order('created_at', { ascending: false });

      if (dateValue) {
        const start = new Date(`${dateValue}T00:00:00`).toISOString();
        const end = new Date(`${dateValue}T23:59:59.999`).toISOString();
        prescQuery = prescQuery.gte('created_at', start).lte('created_at', end);
      } else {
        prescQuery = prescQuery.limit(200);
      }

      const [prescRes, allDrugs, allCatalogs, batchRes, logRes] = await Promise.all([
        prescQuery,
        fetchAllActive('drugs', 'name'),
        fetchAllActive('drug_catalogs', 'name'),
        supabase.from('drug_batches').select('*, drugs(name, unit)').order('expiry_date', { ascending: true }),
        supabase.from('drug_stock_logs').select('*, drugs(name, unit)').order('created_at', { ascending: false }).limit(50)
      ]);

      if (prescRes.error) throw prescRes.error;

      prescriptions = prescRes.data || [];
      drugs = allDrugs;
      drugCatalogs = allCatalogs;
      drugBatches = batchRes.data || [];
      stockLogs = logRes.data || [];
    } catch (e) {
      console.error('Gagal memuat data:', e);
    } finally {
      loading = false;
    }
  }

  function openStockIn(drug = null) {
    modalError = '';
    stockForm = {
      drug_id: drug?.drug_id || drugs[0]?.drug_id || '',
      change_type: 'in',
      quantity: 0,
      batch_number: '',
      expiry_date: '',
      funding_source: drug?.funding_source || 'BLUD',
      buy_price: drug?.buy_price ?? '',
      reference: '',
      notes: ''
    };
    showStockModal = true;
  }

  async function submitStockAdjust() {
    if (!stockForm.drug_id) {
      modalError = 'Pilih obat terlebih dahulu';
      return;
    }
    saving = true;
    modalError = '';
    try {
      const { error } = await supabase.rpc('adjust_puskesmas_drug_stock', {
        p_drug_id: stockForm.drug_id,
        p_change_type: stockForm.change_type,
        p_quantity: parseInt(stockForm.quantity || 0, 10),
        p_batch_number: stockForm.batch_number?.trim() || null,
        p_expiry_date: stockForm.expiry_date || null,
        p_funding_source: stockForm.funding_source || null,
        p_buy_price: stockForm.buy_price !== '' && stockForm.buy_price !== null ? Number(stockForm.buy_price) : null,
        p_notes: stockForm.notes?.trim() || null,
        p_reference: stockForm.reference?.trim() || null
      });
      if (error) throw error;
      showStockModal = false;
      feedbackMsg = 'Stok obat & batch berhasil diperbarui.';
      await loadData(filterDate);
    } catch (e) {
      console.error('Gagal update stok:', e);
      modalError = e.message || 'Gagal memperbarui stok';
    } finally {
      saving = false;
    }
  }

  function openCatalogModal() {
    modalError = '';
    catalogForm = {
      catalog_id: '',
      buy_price: 0,
      sell_price: 0,
      initial_stock: 0,
      min_stock: 10,
      funding_source: 'BLUD',
      batch_number: '',
      expiry_date: ''
    };
    showCatalogModal = true;
  }

  async function submitCatalogActivate() {
    if (!catalogForm.catalog_id) {
      modalError = 'Pilih obat dari katalog global';
      return;
    }
    saving = true;
    modalError = '';
    try {
      const { error } = await supabase.rpc('activate_catalog_drug', {
        p_catalog_id: catalogForm.catalog_id,
        p_buy_price: Number(catalogForm.buy_price) || 0,
        p_sell_price: Number(catalogForm.sell_price) || 0,
        p_initial_stock: parseInt(catalogForm.initial_stock || 0, 10),
        p_min_stock: parseInt(catalogForm.min_stock || 10, 10),
        p_funding_source: catalogForm.funding_source || 'BLUD',
        p_expiry_date: catalogForm.expiry_date || null,
        p_batch_number: catalogForm.batch_number?.trim() || null,
        p_puskesmas_id: null
      });
      if (error) throw error;
      showCatalogModal = false;
      feedbackMsg = 'Obat dari katalog global berhasil ditambahkan ke stok Puskesmas.';
      await loadData(filterDate);
    } catch (e) {
      console.error('Gagal aktivasi obat:', e);
      modalError = e.message || 'Gagal mengaktifkan obat';
    } finally {
      saving = false;
    }
  }

  function goToPrescription(id) {
    goto(appPath(`/farmasi/resep/${id}`));
  }

  $effect(() => {
    const currentDate = filterDate;
    loadData(currentDate);
  });

  $effect(() => {
    if (activeTab === 'lplpo') {
      loadLplpoLogs(lplpoStart);
    }
  });
</script>

<svelte:head>
  <title>Farmasi - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <div>
    <h1 class="text-2xl font-bold text-gray-900">Farmasi</h1>
    <p class="text-sm text-gray-500 mt-1">Kelola resep obat, stok per Puskesmas, batch, dan sumber anggaran</p>
  </div>

  {#if feedbackMsg}
    <div class="p-4 bg-emerald-50 border border-emerald-200 rounded-xl flex items-center justify-between text-sm text-emerald-700">
      <span>{feedbackMsg}</span>
      <button onclick={() => (feedbackMsg = '')} class="font-bold text-emerald-500 hover:text-emerald-700">✕</button>
    </div>
  {/if}

  {#if nearExpiryBatches.length > 0}
    <div class="p-4 bg-amber-50 border border-amber-200 rounded-xl flex flex-col sm:flex-row sm:items-center justify-between gap-2 text-sm text-amber-800">
      <div class="flex items-center gap-2">
        <span class="px-2 py-0.5 rounded-full bg-amber-200 text-amber-900 font-semibold text-xs">
          Peringatan EXP &lt; 90 Hari
        </span>
        <span>
          Terdapat <strong>{nearExpiryBatches.length}</strong> batch obat yang akan kadaluarsa dalam 90 hari ke depan (atau sudah kadaluarsa).
        </span>
      </div>
      <button
        type="button"
        onclick={() => (activeTab = 'batches')}
        class="text-xs font-semibold text-amber-900 underline hover:text-amber-700 whitespace-nowrap"
      >
        Lihat Batch
      </button>
    </div>
  {/if}

  <div class="card">
    <div class="flex gap-2 mb-6 border-b border-gray-200 pb-2 overflow-x-auto">
      <button
        onclick={() => activeTab = 'prescriptions'}
        class="px-4 py-2 rounded-lg font-medium text-sm whitespace-nowrap transition-colors {activeTab === 'prescriptions' ? 'bg-emerald-600 text-white' : 'text-gray-600 hover:bg-gray-100'}"
      >
        Resep Masuk
      </button>
      <button
        onclick={() => activeTab = 'stock'}
        class="px-4 py-2 rounded-lg font-medium text-sm whitespace-nowrap transition-colors {activeTab === 'stock' ? 'bg-emerald-600 text-white' : 'text-gray-600 hover:bg-gray-100'}"
      >
        Stok Obat
      </button>
      <button
        onclick={() => activeTab = 'batches'}
        class="px-4 py-2 rounded-lg font-medium text-sm whitespace-nowrap transition-colors flex items-center gap-1.5 {activeTab === 'batches' ? 'bg-emerald-600 text-white' : 'text-gray-600 hover:bg-gray-100'}"
      >
        <span>Batch &amp; Mutasi Stok</span>
        {#if nearExpiryBatches.length > 0}
          <span class="px-1.5 py-0.5 text-[10px] font-bold rounded-full {activeTab === 'batches' ? 'bg-white text-amber-700' : 'bg-amber-100 text-amber-800'}">
            {nearExpiryBatches.length}
          </span>
        {/if}
      </button>
      <button
        onclick={() => activeTab = 'lplpo'}
        class="px-4 py-2 rounded-lg font-medium text-sm whitespace-nowrap transition-colors {activeTab === 'lplpo' ? 'bg-emerald-600 text-white' : 'text-gray-600 hover:bg-gray-100'}"
      >
        LPLPO
      </button>
    </div>

    {#if loading}
      <div class="flex items-center justify-center h-64">
        <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
      </div>
    {:else if activeTab === 'prescriptions'}
      <div>
        <div class="flex flex-col sm:flex-row gap-3 mb-4">
          <div class="flex-1 relative">
            <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
            </svg>
            <input type="text" bind:value={searchPrescription} placeholder="Cari ID Rawat Jalan (vst-...), No Antrian, No RM, atau nama..." class="input-field pl-10 font-mono text-sm" />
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
          </div>
        </div>
        {#if filteredPrescriptions.length === 0}
          <div class="text-center py-12 text-gray-400">
            <p class="font-medium">Tidak ada resep ditemukan</p>
          </div>
        {:else}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">ID Rawat Jalan</th>
                  <th class="table-header px-4 py-3 text-left">No. Antrian</th>
                  <th class="table-header px-4 py-3 text-left">No RM</th>
                  <th class="table-header px-4 py-3 text-left">Pasien</th>
                  <th class="table-header px-4 py-3 text-left">Dokter</th>
                  <th class="table-header px-4 py-3 text-left">Poli</th>
                  <th class="table-header px-4 py-3 text-left">Tanggal</th>
                  <th class="table-header px-4 py-3 text-left">Item</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredPrescriptions as presc}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell">
                      <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                        {presc.visit_id || presc.patient_visitations?.visit_id || '-'}
                      </span>
                    </td>
                    <td class="table-cell">
                      <QueueBadge queueNumber={presc.patient_visitations?.queue_number} />
                    </td>
                    <td class="table-cell font-mono text-xs">{presc.patient_visitations?.patients?.no_rm || '-'}</td>
                    <td class="table-cell font-medium">{presc.patient_visitations?.patients?.full_name || '-'}</td>
                    <td class="table-cell">{presc.employees?.full_name || '-'}</td>
                    <td class="table-cell">{presc.patient_visitations?.clinics?.name || '-'}</td>
                    <td class="table-cell text-xs text-gray-500">{formatDate(presc.created_at)}</td>
                    <td class="table-cell">{presc.prescription_items?.length || 0} obat</td>
                    <td class="table-cell">
                      {#if presc.status === 'dispensed'}
                        <span class="badge badge-success">Sudah Diambil</span>
                      {:else if presc.status === 'cancelled'}
                        <span class="badge badge-danger">Dibatalkan</span>
                      {:else}
                        <span class="badge badge-warning">Menunggu</span>
                      {/if}
                    </td>
                    <td class="table-cell">
                      <button
                        onclick={() => goToPrescription(presc.id)}
                        class="text-sm font-medium text-emerald-600 hover:text-emerald-700 transition-colors"
                      >
                        Lihat Detail
                      </button>
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>
        {/if}
      </div>
    {:else if activeTab === 'stock'}
      <div>
        <div class="flex flex-col sm:flex-row gap-3 mb-4">
          <div class="flex-1 relative">
            <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
            </svg>
            <input type="text" bind:value={searchDrug} placeholder="Cari nama obat..." class="input-field pl-10" />
          </div>
          <div class="flex flex-wrap gap-2">
            <button onclick={openCatalogModal} class="btn-secondary text-sm">
              + Ambil dari Katalog Global
            </button>
            <button onclick={() => openStockIn()} class="btn-primary text-sm">
              + Stok Masuk / Batch
            </button>
          </div>
        </div>
        {#if filteredDrugs.length === 0}
          <div class="text-center py-12 text-gray-400">
            <p class="font-medium">Tidak ada obat ditemukan</p>
          </div>
        {:else}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Nama Obat</th>
                  <th class="table-header px-4 py-3 text-left">Sumber</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Stok</th>
                  <th class="table-header px-4 py-3 text-left">Min. Stok</th>
                  <th class="table-header px-4 py-3 text-left">Kadaluarsa</th>
                  <th class="table-header px-4 py-3 text-left">Harga Jual</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredDrugs.slice(0, 150) as drug}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell">
                      <div class="font-medium text-gray-900">{drug.name}</div>
                      <div class="text-xs text-gray-400 flex items-center gap-1.5 mt-0.5">
                        <span>{drug.generic_name || '-'}</span>
                        {#if drug.catalog_id}
                          <span class="px-1.5 rounded bg-blue-50 text-blue-700 text-[10px] font-medium border border-blue-200">Katalog</span>
                        {/if}
                      </div>
                    </td>
                    <td class="table-cell"><span class="badge badge-info">{drug.funding_source || 'BLUD'}</span></td>
                    <td class="table-cell">{drug.category || '-'}</td>
                    <td class="table-cell font-medium">{drug.stock} {drug.unit}</td>
                    <td class="table-cell">{drug.min_stock}</td>
                    <td class="table-cell text-xs text-gray-500">{drug.expiry_date ? formatDate(drug.expiry_date) : '-'}</td>
                    <td class="table-cell">{formatCurrency(drug.sell_price)}</td>
                    <td class="table-cell">
                      {#if drug.stock <= 0}
                        <span class="badge badge-danger">Habis</span>
                      {:else if drug.stock <= drug.min_stock}
                        <span class="badge badge-warning">Menipis</span>
                      {:else}
                        <span class="badge badge-success">Tersedia</span>
                      {/if}
                    </td>
                    <td class="table-cell">
                      <button
                        onclick={() => openStockIn(drug)}
                        class="text-xs font-semibold text-emerald-600 hover:text-emerald-700"
                      >
                        + Stok
                      </button>
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>
          {#if filteredDrugs.length > 150}
            <p class="mt-3 text-xs text-gray-500 text-right">
              Menampilkan 150 dari {filteredDrugs.length.toLocaleString('id-ID')} item obat & BMHP. Gunakan kolom pencarian untuk menyaring item tertentu.
            </p>
          {/if}
        {/if}
      </div>

    {:else if activeTab === 'lplpo'}
      <div class="space-y-4">
        <div class="flex flex-col lg:flex-row lg:items-end justify-between gap-3">
          <div class="flex flex-wrap items-end gap-3">
            <div>
              <label class="label text-xs" for="lplpo-month">Bulan</label>
              <input
                id="lplpo-month"
                type="month"
                value={lplpoMonth}
                onchange={(e) => handleLplpoMonthChange(e.currentTarget.value)}
                class="input-field w-40"
              />
            </div>
            <div>
              <label class="label text-xs" for="lplpo-start">Dari Tanggal</label>
              <input id="lplpo-start" type="date" bind:value={lplpoStart} class="input-field w-40" />
            </div>
            <div>
              <label class="label text-xs" for="lplpo-end">Sampai Tanggal</label>
              <input id="lplpo-end" type="date" bind:value={lplpoEnd} class="input-field w-40" />
            </div>
            <div>
              <label class="label text-xs" for="lplpo-search">Cari Obat</label>
              <input
                id="lplpo-search"
                type="text"
                bind:value={lplpoSearch}
                placeholder="Filter nama obat..."
                class="input-field w-48"
              />
            </div>
          </div>
          <div class="flex flex-wrap gap-2">
            <button type="button" onclick={exportLplpoCsv} class="btn-secondary text-sm">
              Ekspor CSV
            </button>
            <button type="button" onclick={printLplpo} class="btn-primary text-sm">
              Cetak LPLPO
            </button>
          </div>
        </div>

        {#if lplpoLoading}
          <div class="flex items-center justify-center h-40">
            <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
          </div>
        {:else if filteredLplpoRows.length === 0}
          <div class="text-center py-12 text-gray-400">
            <p class="font-medium">Tidak ada data obat untuk periode ini</p>
          </div>
        {:else}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-3 py-3 text-left">Nama Obat</th>
                  <th class="table-header px-3 py-3 text-left">Satuan</th>
                  <th class="table-header px-3 py-3 text-right">Stok Awal</th>
                  <th class="table-header px-3 py-3 text-right">Penerimaan</th>
                  <th class="table-header px-3 py-3 text-right">Persediaan</th>
                  <th class="table-header px-3 py-3 text-right">Pemakaian</th>
                  <th class="table-header px-3 py-3 text-right">Sisa Stok</th>
                  <th class="table-header px-3 py-3 text-right">Stok Optimum</th>
                  <th class="table-header px-3 py-3 text-right">Permintaan</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredLplpoRows.slice(0, 150) as row}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-medium text-gray-900">{row.name}</td>
                    <td class="table-cell text-xs text-gray-500">{row.unit}</td>
                    <td class="table-cell text-right font-mono text-xs">{row.stok_awal}</td>
                    <td class="table-cell text-right font-mono text-xs text-emerald-700">{row.penerimaan}</td>
                    <td class="table-cell text-right font-mono text-xs">{row.persediaan}</td>
                    <td class="table-cell text-right font-mono text-xs text-amber-700">{row.pemakaian}</td>
                    <td class="table-cell text-right font-mono text-xs font-semibold">{row.sisa_stok}</td>
                    <td class="table-cell text-right font-mono text-xs">{row.stok_optimum}</td>
                    <td class="table-cell text-right font-mono text-xs font-bold {row.permintaan > 0 ? 'text-red-600' : 'text-gray-500'}">
                      {row.permintaan}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>
          {#if filteredLplpoRows.length > 150}
            <p class="text-xs text-gray-500 text-right">
              Menampilkan 150 dari {filteredLplpoRows.length.toLocaleString('id-ID')} item. Ekspor CSV atau Cetak LPLPO untuk melihat seluruh data.
            </p>
          {/if}
        {/if}
      </div>

    {:else}
      <div class="space-y-8">
        <div>
          <div class="flex items-center justify-between mb-3">
            <h3 class="text-base font-semibold text-gray-900">Batch Obat Aktif (FEFO)</h3>
            <button onclick={() => openStockIn()} class="btn-primary text-xs">+ Terima Batch Baru</button>
          </div>
          {#if drugBatches.length === 0}
            <p class="text-sm text-gray-400 py-6 text-center">Belum ada catatan batch obat.</p>
          {:else}
            <div class="overflow-x-auto">
              <table class="w-full">
                <thead>
                  <tr>
                    <th class="table-header px-4 py-3 text-left">Obat</th>
                    <th class="table-header px-4 py-3 text-left">No. Batch</th>
                    <th class="table-header px-4 py-3 text-left">Sumber</th>
                    <th class="table-header px-4 py-3 text-left">Kadaluarsa</th>
                    <th class="table-header px-4 py-3 text-left">Sisa / Awal</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  {#each drugBatches as b}
                    <tr class="hover:bg-gray-50">
                      <td class="table-cell font-medium">{b.drugs?.name || b.drug_id}</td>
                      <td class="table-cell font-mono text-xs">{b.batch_number}</td>
                      <td class="table-cell"><span class="badge badge-info">{b.funding_source || 'BLUD'}</span></td>
                      <td class="table-cell text-xs">{b.expiry_date ? formatDate(b.expiry_date) : '-'}</td>
                      <td class="table-cell font-semibold">
                        {b.qty_remaining} / {b.qty_initial} {b.drugs?.unit || ''}
                      </td>
                    </tr>
                  {/each}
                </tbody>
              </table>
            </div>
          {/if}
        </div>

        <div>
          <h3 class="text-base font-semibold text-gray-900 mb-3">Riwayat Mutasi Stok (50 Terakhir)</h3>
          {#if stockLogs.length === 0}
            <p class="text-sm text-gray-400 py-6 text-center">Belum ada riwayat mutasi stok.</p>
          {:else}
            <div class="overflow-x-auto">
              <table class="w-full">
                <thead>
                  <tr>
                    <th class="table-header px-4 py-3 text-left">Tanggal</th>
                    <th class="table-header px-4 py-3 text-left">Obat</th>
                    <th class="table-header px-4 py-3 text-left">Jenis</th>
                    <th class="table-header px-4 py-3 text-left">Jumlah</th>
                    <th class="table-header px-4 py-3 text-left">Referensi</th>
                    <th class="table-header px-4 py-3 text-left">Catatan</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  {#each stockLogs as log}
                    <tr class="hover:bg-gray-50">
                      <td class="table-cell text-xs text-gray-500">{formatDate(log.created_at)}</td>
                      <td class="table-cell font-medium">{log.drugs?.name || log.drug_id}</td>
                      <td class="table-cell">
                        <span class="badge {log.change_type === 'in' ? 'badge-success' : log.change_type === 'out' ? 'badge-warning' : 'badge-info'}">
                          {log.change_type === 'in' ? 'Masuk' : log.change_type === 'out' ? 'Keluar' : 'Penyesuaian'}
                        </span>
                      </td>
                      <td class="table-cell font-mono text-xs">{log.quantity} {log.drugs?.unit || ''}</td>
                      <td class="table-cell font-mono text-xs">{log.reference || '-'}</td>
                      <td class="table-cell text-xs text-gray-500">{log.notes || '-'}</td>
                    </tr>
                  {/each}
                </tbody>
              </table>
            </div>
          {/if}
        </div>
      </div>
    {/if}
  </div>
</div>

{#if showStockModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showStockModal = false)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-lg w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <h3 class="text-lg font-bold text-gray-900">Kelola Stok &amp; Batch Obat</h3>
        <button onclick={() => (showStockModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>
      <div class="p-6 space-y-4">
        {#if modalError}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-600">{modalError}</div>
        {/if}
        <div>
          <label class="label">Obat *</label>
          <select bind:value={stockForm.drug_id} class="select-field">
            {#each drugs as d}
              <option value={d.drug_id}>{d.name} (Stok saat ini: {d.stock} {d.unit})</option>
            {/each}
          </select>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Tipe Mutasi</label>
            <select bind:value={stockForm.change_type} class="select-field">
              <option value="in">Stok Masuk (Tambah)</option>
              <option value="adjustment">Stok Opname (Set Total)</option>
            </select>
          </div>
          <div>
            <label class="label">{stockForm.change_type === 'in' ? 'Jumlah Masuk *' : 'Total Stok Baru *'}</label>
            <input type="number" min="0" bind:value={stockForm.quantity} class="input-field" />
          </div>
        </div>
        {#if stockForm.change_type === 'in'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label class="label">Sumber Anggaran</label>
              <select bind:value={stockForm.funding_source} class="select-field">
                {#each DRUG_FUNDING_SOURCES as fs}<option value={fs.value}>{fs.label}</option>{/each}
              </select>
            </div>
            <div>
              <label class="label">No. Batch</label>
              <input type="text" bind:value={stockForm.batch_number} class="input-field" placeholder="Contoh: B2611A" />
            </div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label class="label">Tanggal Kadaluarsa</label>
              <input type="date" bind:value={stockForm.expiry_date} class="input-field" />
            </div>
            <div>
              <label class="label">Harga Beli</label>
              <input type="number" min="0" bind:value={stockForm.buy_price} class="input-field" />
            </div>
          </div>
        {/if}
        <div>
          <label class="label">No. Faktur / Referensi</label>
          <input type="text" bind:value={stockForm.reference} class="input-field" placeholder="Opsional" />
        </div>
        <div>
          <label class="label">Catatan</label>
          <input type="text" bind:value={stockForm.notes} class="input-field" placeholder="Catatan penerimaan/penyesuaian..." />
        </div>
      </div>
      <div class="p-6 border-t border-gray-200 flex justify-end gap-3">
        <button onclick={() => (showStockModal = false)} class="btn-secondary">Batal</button>
        <button onclick={submitStockAdjust} disabled={saving} class="btn-primary">
          {saving ? 'Menyimpan...' : 'Simpan'}
        </button>
      </div>
    </div>
  </div>
{/if}

{#if showCatalogModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showCatalogModal = false)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-lg w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <h3 class="text-lg font-bold text-gray-900">Ambil Obat dari Katalog Global</h3>
        <button onclick={() => (showCatalogModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>
      <div class="p-6 space-y-4">
        {#if modalError}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-600">{modalError}</div>
        {/if}
        <div>
          <label class="label">Obat Katalog Global *</label>
          <select bind:value={catalogForm.catalog_id} class="select-field">
            <option value="">-- Pilih Obat Katalog --</option>
            {#each drugCatalogs as cat}
              <option value={cat.catalog_id}>{cat.name} ({cat.unit})</option>
            {/each}
          </select>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Sumber Anggaran</label>
            <select bind:value={catalogForm.funding_source} class="select-field">
              {#each DRUG_FUNDING_SOURCES as fs}<option value={fs.value}>{fs.label}</option>{/each}
            </select>
          </div>
          <div>
            <label class="label">No. Batch Awal</label>
            <input type="text" bind:value={catalogForm.batch_number} class="input-field" />
          </div>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div><label class="label">Stok Awal</label><input type="number" min="0" bind:value={catalogForm.initial_stock} class="input-field" /></div>
          <div><label class="label">Min. Stok</label><input type="number" min="0" bind:value={catalogForm.min_stock} class="input-field" /></div>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div><label class="label">Harga Beli</label><input type="number" min="0" bind:value={catalogForm.buy_price} class="input-field" /></div>
          <div><label class="label">Harga Jual</label><input type="number" min="0" bind:value={catalogForm.sell_price} class="input-field" /></div>
        </div>
        <div><label class="label">Tanggal Kadaluarsa</label><input type="date" bind:value={catalogForm.expiry_date} class="input-field" /></div>
      </div>
      <div class="p-6 border-t border-gray-200 flex justify-end gap-3">
        <button onclick={() => (showCatalogModal = false)} class="btn-secondary">Batal</button>
        <button onclick={submitCatalogActivate} disabled={saving} class="btn-primary">
          {saving ? 'Menyimpan...' : 'Aktifkan'}
        </button>
      </div>
    </div>
  </div>
{/if}

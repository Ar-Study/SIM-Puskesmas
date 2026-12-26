<script>
  import { onMount } from 'svelte';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, logAudit } from '$lib/auth';
  import { formatDateTime, formatCurrency } from '$lib/utils/helpers';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  let profile = $state(null);
  let orders = $state([]);
  let catalog = $state([]);
  let loading = $state(true);
  let saving = $state(false);
  let search = $state('');
  let filterDate = $state('');
  let activeTab = $state('incoming');
  let selectedOrder = $state(null);
  let findingsForm = $state({ findings: '', impression: '', notes: '' });
  let toast = $state({ show: false, message: '', type: 'success' });

  // Catalog Add Modal
  let showCatalogModal = $state(false);
  let catalogForm = $state({
    test_name: '',
    modality: 'X-Ray',
    category: 'Radiografi Konvensional',
    price: 85000,
    preparation: '',
    description: ''
  });

  function showToast(message, type = 'success') {
    toast = { show: true, message, type };
    setTimeout(() => { toast.show = false; }, 3500);
  }

  let filteredOrders = $derived(
    orders.filter(o => {
      const q = search.toLowerCase();
      const matchSearch = !search ||
        o.visit_id?.toLowerCase().includes(q) ||
        o.test_name?.toLowerCase().includes(q) ||
        o.modality?.toLowerCase().includes(q) ||
        o.patient_visitations?.queue_number?.toLowerCase().includes(q) ||
        o.patient_visitations?.patients?.no_rm?.toLowerCase().includes(q) ||
        o.patient_visitations?.patients?.full_name?.toLowerCase().includes(q);
      const matchTab =
        (activeTab === 'incoming' && (o.status === 'ordered' || o.status === 'in_progress')) ||
        (activeTab === 'completed' && o.status === 'completed');
      return matchSearch && matchTab;
    })
  );

  async function loadData(dateValue = filterDate) {
    loading = true;
    try {
      let query = supabase
        .from('radiology_orders')
        .select(`
          *,
          radiology_test_catalog (id, test_name, modality, category, price),
          patient_visitations (
            visit_id,
            queue_number,
            patients (full_name, no_rm),
            clinics (name)
          )
        `)
        .order('order_date', { ascending: false });

      if (dateValue) {
        const start = new Date(`${dateValue}T00:00:00`).toISOString();
        const end = new Date(`${dateValue}T23:59:59.999`).toISOString();
        query = query.gte('order_date', start).lte('order_date', end);
      } else {
        query = query.limit(200);
      }

      const [ordersRes, catRes] = await Promise.all([
        query,
        supabase.from('radiology_test_catalog').select('*').eq('is_active', true).order('modality').order('test_name')
      ]);

      if (ordersRes.error) throw ordersRes.error;
      if (catRes.error) throw catRes.error;

      orders = ordersRes.data || [];
      catalog = catRes.data || [];
    } catch (e) {
      console.error('Gagal memuat data radiologi:', e);
      showToast('Gagal memuat data radiologi: ' + e.message, 'error');
    } finally {
      loading = false;
    }
  }

  function openOrderDetail(order) {
    selectedOrder = order;
    findingsForm = {
      findings: order.findings || '',
      impression: order.impression || '',
      notes: order.notes || ''
    };
  }

  async function markInProgress() {
    if (!selectedOrder) return;
    saving = true;
    try {
      const { error } = await supabase
        .from('radiology_orders')
        .update({ status: 'in_progress' })
        .eq('id', selectedOrder.id);
      if (error) throw error;
      selectedOrder = { ...selectedOrder, status: 'in_progress' };
      await loadData(filterDate);
      showToast('Status pemeriksaan diubah ke Diproses');
    } catch (e) {
      showToast('Gagal mengubah status: ' + e.message, 'error');
    } finally {
      saving = false;
    }
  }

  async function saveExpertise(e) {
    e.preventDefault();
    if (!selectedOrder) return;
    saving = true;
    try {
      const { error } = await supabase
        .from('radiology_orders')
        .update({
          findings: findingsForm.findings.trim() || null,
          impression: findingsForm.impression.trim() || null,
          notes: findingsForm.notes.trim() || null,
          status: 'completed',
          completed_by: profile?.profilePersisted ? profile.id : null,
          completed_at: new Date().toISOString()
        })
        .eq('id', selectedOrder.id);
      if (error) throw error;

      await logAudit(
        'UPDATE',
        'radiology_orders',
        String(selectedOrder.id),
        {
          status: selectedOrder.status,
          findings: selectedOrder.findings || null,
          impression: selectedOrder.impression || null
        },
        {
          status: 'completed',
          visit_id: selectedOrder.visit_id || null,
          test_name: selectedOrder.test_name,
          findings: findingsForm.findings.trim() || null,
          impression: findingsForm.impression.trim() || null
        }
      );

      selectedOrder = null;
      await loadData(filterDate);
      showToast('Hasil bacaan radiologi berhasil disimpan');
    } catch (err) {
      showToast('Gagal menyimpan hasil radiologi: ' + err.message, 'error');
    } finally {
      saving = false;
    }
  }

  async function addCatalogItem(e) {
    e.preventDefault();
    saving = true;
    try {
      const { error } = await supabase.from('radiology_test_catalog').insert({
        test_name: catalogForm.test_name.trim(),
        modality: catalogForm.modality,
        category: catalogForm.category,
        price: Number(catalogForm.price || 0),
        preparation: catalogForm.preparation || null,
        description: catalogForm.description || null,
        is_active: true
      });
      if (error) throw error;
      showCatalogModal = false;
      catalogForm = { test_name: '', modality: 'X-Ray', category: 'Radiografi Konvensional', price: 85000, preparation: '', description: '' };
      await loadData(filterDate);
      showToast('Jenis pemeriksaan radiologi ditambahkan');
    } catch (err) {
      showToast('Gagal menambah katalog: ' + err.message, 'error');
    } finally {
      saving = false;
    }
  }

  onMount(async () => {
    try {
      const u = await getCurrentUser();
      profile = u?.profile || null;
    } catch (e) {
      console.error(e);
    }
  });

  $effect(() => {
    const current = filterDate;
    loadData(current);
  });
</script>

<svelte:head>
  <title>Radiologi - SMARTHEALTH</title>
</svelte:head>

{#if toast.show}
  <div class="fixed top-4 right-4 z-50">
    <div class="px-4 py-3 rounded-xl shadow-lg border text-sm font-medium {toast.type === 'error' ? 'bg-red-50 text-red-700 border-red-200' : 'bg-emerald-50 text-emerald-700 border-emerald-200'}">
      {toast.message}
    </div>
  </div>
{/if}

<div class="space-y-6">
  <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
    <div>
      <h1 class="text-xl sm:text-2xl font-bold text-gray-900">Radiologi & Diagnostik Pencitraan</h1>
      <p class="text-sm text-gray-500 mt-1">Kelola order X-Ray, USG, EKG, dan input hasil bacaan (expertise)</p>
    </div>
    {#if activeTab === 'catalog' && ['super_admin', 'admin', 'radiologi'].includes(profile?.role)}
      <button type="button" onclick={() => (showCatalogModal = true)} class="btn-primary w-fit">
        + Tambah Pemeriksaan
      </button>
    {/if}
  </div>

  <div class="card">
    <div class="flex flex-col lg:flex-row gap-3 mb-6">
      <div class="flex-1 relative">
        <svg class="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-gray-400" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M21 21l-5.197-5.197m0 0A7.5 7.5 0 105.196 5.196a7.5 7.5 0 0010.607 10.607z" />
        </svg>
        <input type="text" bind:value={search} placeholder="Cari ID Kunjungan, No Antrian, No RM, Nama, atau Pemeriksaan..." class="input-field pl-10" />
      </div>
      <div class="flex flex-wrap items-center gap-2">
        {#if activeTab !== 'catalog'}
          <input type="date" bind:value={filterDate} aria-label="Filter tanggal" class="input-field w-full sm:w-44" />
          <button
            type="button"
            onclick={() => (filterDate = getLocalDateString())}
            class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {filterDate === getLocalDateString() ? 'bg-primary-600 text-white border-primary-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
          >
            Hari Ini
          </button>
          <button
            type="button"
            onclick={() => (filterDate = '')}
            class="px-3 py-2 rounded-lg text-xs font-medium border transition-colors {!filterDate ? 'bg-primary-600 text-white border-primary-600' : 'bg-white text-gray-700 border-gray-200 hover:bg-gray-50'}"
          >
            Semua
          </button>
        {/if}
        <button
          type="button"
          onclick={() => (activeTab = 'incoming')}
          class="px-4 py-2 rounded-lg font-medium text-sm transition-colors {activeTab === 'incoming' ? 'bg-primary-600 text-white' : 'bg-gray-100 text-gray-600 hover:bg-gray-200'}"
        >
          Order Masuk
        </button>
        <button
          type="button"
          onclick={() => (activeTab = 'completed')}
          class="px-4 py-2 rounded-lg font-medium text-sm transition-colors {activeTab === 'completed' ? 'bg-primary-600 text-white' : 'bg-gray-100 text-gray-600 hover:bg-gray-200'}"
        >
          Selesai
        </button>
        <button
          type="button"
          onclick={() => (activeTab = 'catalog')}
          class="px-4 py-2 rounded-lg font-medium text-sm transition-colors {activeTab === 'catalog' ? 'bg-primary-600 text-white' : 'bg-gray-100 text-gray-600 hover:bg-gray-200'}"
        >
          Katalog Radiologi
        </button>
      </div>
    </div>

    {#if loading}
      <div class="flex items-center justify-center h-64">
        <div class="w-8 h-8 border-4 border-primary-100 border-t-primary-600 rounded-full animate-spin"></div>
      </div>
    {:else if activeTab === 'catalog'}
      <div class="overflow-x-auto">
        <table class="w-full">
          <thead>
            <tr>
              <th class="table-header px-4 py-3 text-left">Modalitas</th>
              <th class="table-header px-4 py-3 text-left">Nama Pemeriksaan</th>
              <th class="table-header px-4 py-3 text-left">Kategori</th>
              <th class="table-header px-4 py-3 text-left">Persiapan</th>
              <th class="table-header px-4 py-3 text-right">Tarif</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each catalog as item}
              <tr class="hover:bg-gray-50">
                <td class="table-cell"><span class="badge badge-info">{item.modality}</span></td>
                <td class="table-cell">
                  <p class="font-medium text-gray-900">{item.test_name}</p>
                  {#if item.description}<p class="text-xs text-gray-400">{item.description}</p>{/if}
                </td>
                <td class="table-cell text-xs text-gray-600">{item.category || '-'}</td>
                <td class="table-cell text-xs text-gray-500">{item.preparation || '-'}</td>
                <td class="table-cell text-right font-semibold">{formatCurrency(item.price)}</td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {:else if filteredOrders.length === 0}
      <div class="text-center py-12 text-gray-400">
        <p class="font-medium">Tidak ada order radiologi</p>
        <p class="text-xs mt-1">Order radiologi dibuat oleh dokter dari workstation Rawat Jalan / IGD.</p>
      </div>
    {:else}
      <div class="overflow-x-auto">
        <table class="w-full">
          <thead>
            <tr>
              <th class="table-header px-4 py-3 text-left">ID / Antrean</th>
              <th class="table-header px-4 py-3 text-left">Pasien</th>
              <th class="table-header px-4 py-3 text-left">Pemeriksaan</th>
              <th class="table-header px-4 py-3 text-left">Indikasi Klinis</th>
              <th class="table-header px-4 py-3 text-left">Waktu Order</th>
              <th class="table-header px-4 py-3 text-left">Status</th>
              <th class="table-header px-4 py-3 text-center">Aksi</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            {#each filteredOrders as o}
              <tr class="hover:bg-gray-50">
                <td class="table-cell space-y-1">
                  <div class="font-mono text-xs font-semibold text-gray-700">{o.visit_id}</div>
                  <QueueBadge queueNumber={o.patient_visitations?.queue_number} />
                </td>
                <td class="table-cell">
                  <p class="font-medium text-gray-900">{o.patient_visitations?.patients?.full_name || '-'}</p>
                  <p class="text-xs font-mono text-gray-500">{o.patient_visitations?.patients?.no_rm || '-'} &bull; {o.patient_visitations?.clinics?.name || '-'}</p>
                </td>
                <td class="table-cell">
                  <p class="font-medium text-gray-900">{o.test_name}</p>
                  <p class="text-xs text-gray-500">{o.modality || '-'} &bull; {formatCurrency(o.radiology_test_catalog?.price || 0)}</p>
                </td>
                <td class="table-cell text-xs text-gray-600 max-w-xs truncate">{o.clinical_indication || '-'}</td>
                <td class="table-cell text-xs text-gray-500 whitespace-nowrap">{formatDateTime(o.order_date)}</td>
                <td class="table-cell">
                  {#if o.status === 'ordered'}
                    <span class="badge badge-warning">Dipesan</span>
                  {:else if o.status === 'in_progress'}
                    <span class="badge badge-info">Diproses</span>
                  {:else if o.status === 'completed'}
                    <span class="badge badge-success">Selesai</span>
                  {:else}
                    <span class="badge badge-gray">Dibatalkan</span>
                  {/if}
                </td>
                <td class="table-cell text-center">
                  <button type="button" onclick={() => openOrderDetail(o)} class="btn-primary btn-sm">
                    {o.status === 'completed' ? 'Lihat Hasil' : 'Input Bacaan'}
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

{#if selectedOrder}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (selectedOrder = null)}>
    <div class="bg-white rounded-2xl shadow-modal max-w-2xl w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <div>
          <h3 class="text-lg font-bold text-gray-900">{selectedOrder.test_name}</h3>
          <p class="text-xs text-gray-500">
            {selectedOrder.patient_visitations?.patients?.full_name || '-'} ({selectedOrder.patient_visitations?.patients?.no_rm || '-'}) &bull; {selectedOrder.visit_id}
          </p>
        </div>
        <button type="button" onclick={() => (selectedOrder = null)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>

      <form onsubmit={saveExpertise} class="p-6 space-y-4">
        <div class="bg-gray-50 rounded-xl p-4 text-xs space-y-1">
          <div><span class="font-semibold text-gray-700">Modalitas:</span> {selectedOrder.modality || '-'}</div>
          <div><span class="font-semibold text-gray-700">Indikasi Klinis:</span> {selectedOrder.clinical_indication || '-'}</div>
          <div><span class="font-semibold text-gray-700">Tarif:</span> {formatCurrency(selectedOrder.radiology_test_catalog?.price || 0)}</div>
        </div>

        {#if selectedOrder.status === 'ordered'}
          <div class="flex justify-end">
            <button type="button" onclick={markInProgress} disabled={saving} class="btn-secondary btn-sm">
              Tandai Sedang Diproses
            </button>
          </div>
        {/if}

        <div>
          <label class="label">Hasil Bacaan / Deskripsi Foto (Findings) *</label>
          <textarea bind:value={findingsForm.findings} rows="4" required class="input-field" placeholder="Tuliskan hasil bacaan radiologi secara detail..."></textarea>
        </div>

        <div>
          <label class="label">Kesan / Kesimpulan (Impression) *</label>
          <textarea bind:value={findingsForm.impression} rows="2" required class="input-field" placeholder="Tuliskan kesimpulan diagnostik..."></textarea>
        </div>

        <div>
          <label class="label">Catatan Tambahan</label>
          <input type="text" bind:value={findingsForm.notes} class="input-field" placeholder="Opsional..." />
        </div>

        <div class="flex justify-end gap-3 pt-4 border-t border-gray-200">
          <button type="button" onclick={() => (selectedOrder = null)} class="btn-secondary">Tutup</button>
          <button type="submit" disabled={saving} class="btn-success">
            {saving ? 'Menyimpan...' : 'Simpan Hasil & Selesai'}
          </button>
        </div>
      </form>
    </div>
  </div>
{/if}

{#if showCatalogModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showCatalogModal = false)}>
    <div class="bg-white rounded-2xl shadow-modal max-w-md w-full" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <h3 class="text-lg font-bold text-gray-900">Tambah Pemeriksaan Radiologi</h3>
        <button type="button" onclick={() => (showCatalogModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>
      <form onsubmit={addCatalogItem} class="p-6 space-y-4">
        <div>
          <label class="label">Nama Pemeriksaan *</label>
          <input type="text" bind:value={catalogForm.test_name} required class="input-field" placeholder="Contoh: Foto Thorax PA" />
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Modalitas *</label>
            <select bind:value={catalogForm.modality} class="select-field">
              <option value="X-Ray">X-Ray</option>
              <option value="USG">USG</option>
              <option value="EKG">EKG</option>
              <option value="CT-Scan">CT-Scan</option>
              <option value="Lainnya">Lainnya</option>
            </select>
          </div>
          <div>
            <label class="label">Tarif (Rp) *</label>
            <input type="number" min="0" bind:value={catalogForm.price} required class="input-field" />
          </div>
        </div>
        <div>
          <label class="label">Kategori</label>
          <input type="text" bind:value={catalogForm.category} class="input-field" />
        </div>
        <div>
          <label class="label">Persiapan Pasien</label>
          <input type="text" bind:value={catalogForm.preparation} class="input-field" />
        </div>
        <div class="flex justify-end gap-3 pt-4 border-t border-gray-200">
          <button type="button" onclick={() => (showCatalogModal = false)} class="btn-secondary">Batal</button>
          <button type="submit" disabled={saving} class="btn-primary">{saving ? 'Menyimpan...' : 'Simpan'}</button>
        </div>
      </form>
    </div>
  </div>
{/if}

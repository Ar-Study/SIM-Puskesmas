<script>
  import { onMount } from 'svelte';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, isAdmin } from '$lib/auth';
  import { formatDateTime } from '$lib/utils/helpers';

  let profile = $state(null);
  let authChecked = $state(false);
  let loading = $state(true);
  let error = $state('');
  let logs = $state([]);
  let userMap = $state({});

  // Filters
  let dateFrom = $state('');
  let dateTo = $state('');
  let actionFilter = $state('');
  let tableFilter = $state('');
  let search = $state('');

  // Modal diff viewer
  let selectedLog = $state(null);

  function appPath(path) {
    return `${base}${path}`;
  }

  let authorized = $derived(isAdmin(profile));

  let availableActions = $derived(
    Array.from(new Set(logs.map((l) => l.action).filter(Boolean))).sort()
  );

  let availableTables = $derived(
    Array.from(new Set(logs.map((l) => l.table_name).filter(Boolean))).sort()
  );

  let filteredLogs = $derived(
    logs.filter((log) => {
      if (actionFilter && log.action !== actionFilter) return false;
      if (tableFilter && log.table_name !== tableFilter) return false;
      if (dateFrom) {
        const start = new Date(`${dateFrom}T00:00:00`).getTime();
        if (new Date(log.created_at).getTime() < start) return false;
      }
      if (dateTo) {
        const end = new Date(`${dateTo}T23:59:59.999`).getTime();
        if (new Date(log.created_at).getTime() > end) return false;
      }
      if (search.trim()) {
        const q = search.trim().toLowerCase();
        const u = userMap[log.user_id];
        const haystack = [
          log.action,
          log.table_name,
          log.record_id,
          log.user_id,
          u?.full_name,
          u?.email,
          log.old_data ? JSON.stringify(log.old_data) : '',
          log.new_data ? JSON.stringify(log.new_data) : ''
        ]
          .filter(Boolean)
          .join(' ')
          .toLowerCase();
        if (!haystack.includes(q)) return false;
      }
      return true;
    })
  );

  function actionBadgeClass(action) {
    const a = String(action || '').toUpperCase();
    if (a.includes('CREATE') || a.includes('INSERT')) return 'badge-success';
    if (a.includes('DELETE') || a.includes('CANCEL')) return 'badge-danger';
    if (a.includes('PAYMENT') || a.includes('DISPENSE')) return 'badge-info';
    return 'badge-warning';
  }

  function formatJson(val) {
    if (val === null || val === undefined) return '-';
    try {
      return JSON.stringify(val, null, 2);
    } catch {
      return String(val);
    }
  }

  async function loadAuditLogs() {
    loading = true;
    error = '';
    try {
      const { data, error: err } = await supabase
        .from('audit_logs')
        .select('*')
        .order('created_at', { ascending: false })
        .limit(200);

      if (err) throw err;
      logs = data || [];

      const userIds = Array.from(new Set(logs.map((l) => l.user_id).filter(Boolean)));
      if (userIds.length > 0) {
        const { data: profiles } = await supabase
          .from('profiles')
          .select('id, full_name, email, role')
          .in('id', userIds);

        const nextMap = {};
        for (const p of profiles || []) {
          nextMap[p.id] = p;
        }
        userMap = nextMap;
      }
    } catch (e) {
      console.error('Gagal memuat audit logs:', e);
      error = e.message || 'Gagal memuat data audit trail';
    } finally {
      loading = false;
    }
  }

  function resetFilters() {
    dateFrom = '';
    dateTo = '';
    actionFilter = '';
    tableFilter = '';
    search = '';
  }

  function escapeCsv(val) {
    const str = val === null || val === undefined ? '' : String(val);
    if (str.includes(',') || str.includes('"') || str.includes('\n')) {
      return `"${str.replace(/"/g, '""')}"`;
    }
    return str;
  }

  function exportCsv() {
    const headers = ['Waktu', 'Pengguna', 'Email', 'Aksi', 'Tabel', 'Record ID', 'Old Data', 'New Data'];
    const rows = filteredLogs.map((log) => {
      const u = userMap[log.user_id];
      return [
        log.created_at || '',
        u?.full_name || log.user_id || '',
        u?.email || '',
        log.action || '',
        log.table_name || '',
        log.record_id || '',
        log.old_data ? JSON.stringify(log.old_data) : '',
        log.new_data ? JSON.stringify(log.new_data) : ''
      ].map(escapeCsv).join(',');
    });

    const csvContent = '\uFEFF' + [headers.join(','), ...rows].join('\n');
    const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `audit-logs-${new Date().toISOString().slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }

  onMount(async () => {
    try {
      const currentUser = await getCurrentUser();
      profile = currentUser?.profile || null;
      authChecked = true;
      if (isAdmin(profile)) {
        await loadAuditLogs();
      } else {
        loading = false;
      }
    } catch (e) {
      console.error(e);
      authChecked = true;
      loading = false;
    }
  });
</script>

<svelte:head>
  <title>Audit Trail - SMARTHEALTH</title>
</svelte:head>

{#if !authChecked}
  <div class="flex items-center justify-center h-64">
    <div class="w-8 h-8 border-4 border-primary-100 border-t-primary-600 rounded-full animate-spin"></div>
  </div>
{:else if !authorized}
  <div class="card max-w-lg mx-auto mt-12 text-center py-10 space-y-4">
    <h2 class="text-xl font-bold text-gray-900">Akses Terbatas</h2>
    <p class="text-sm text-gray-500">
      Halaman Audit Trail hanya dapat diakses oleh Administrator (Super Admin / Admin).
    </p>
    <a href={appPath('/')} class="btn-primary inline-flex">
      Kembali ke Dashboard
    </a>
  </div>
{:else}
  <div class="space-y-6">
    <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
      <div>
        <h1 class="text-2xl font-bold text-gray-900">Audit Trail</h1>
        <p class="text-sm text-gray-500 mt-1">Riwayat aktivitas & perubahan data sistem (200 log terbaru)</p>
      </div>
      <div class="flex items-center gap-2">
        <button
          type="button"
          onclick={loadAuditLogs}
          disabled={loading}
          class="btn-secondary text-sm"
        >
          Muat Ulang
        </button>
        <button
          type="button"
          onclick={exportCsv}
          disabled={filteredLogs.length === 0}
          class="btn-primary text-sm flex items-center gap-2 disabled:opacity-50"
        >
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 0 0 5.25 21h13.5A2.25 2.25 0 0 0 21 18.75V16.5M16.5 12 12 16.5m0 0L7.5 12m4.5 4.5V3" />
          </svg>
          Ekspor CSV
        </button>
      </div>
    </div>

    <div class="card space-y-4">
      <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-5 gap-3">
        <div class="lg:col-span-2">
          <label for="audit-search" class="label">Pencarian</label>
          <input
            id="audit-search"
            type="text"
            bind:value={search}
            placeholder="Cari user, email, tabel, record ID, atau data..."
            class="input-field"
          />
        </div>
        <div>
          <label for="audit-action" class="label">Aksi</label>
          <select id="audit-action" bind:value={actionFilter} class="select-field">
            <option value="">Semua Aksi</option>
            {#each availableActions as act}
              <option value={act}>{act}</option>
            {/each}
          </select>
        </div>
        <div>
          <label for="audit-table" class="label">Tabel</label>
          <select id="audit-table" bind:value={tableFilter} class="select-field">
            <option value="">Semua Tabel</option>
            {#each availableTables as tbl}
              <option value={tbl}>{tbl}</option>
            {/each}
          </select>
        </div>
        <div class="flex items-end">
          <button type="button" onclick={resetFilters} class="btn-secondary w-full text-sm">
            Reset Filter
          </button>
        </div>
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-4 gap-3">
        <div>
          <label for="audit-from" class="label">Dari Tanggal</label>
          <input id="audit-from" type="date" bind:value={dateFrom} class="input-field" />
        </div>
        <div>
          <label for="audit-to" class="label">Sampai Tanggal</label>
          <input id="audit-to" type="date" bind:value={dateTo} class="input-field" />
        </div>
        <div class="sm:col-span-2 flex items-end justify-end text-xs text-gray-500">
          Menampilkan <strong class="mx-1 text-gray-800">{filteredLogs.length}</strong> dari {logs.length} log
        </div>
      </div>

      {#if error}
        <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-700">
          {error}
        </div>
      {/if}

      {#if loading}
        <div class="flex items-center justify-center h-48">
          <div class="w-8 h-8 border-4 border-primary-100 border-t-primary-600 rounded-full animate-spin"></div>
        </div>
      {:else if filteredLogs.length === 0}
        <div class="text-center py-12 text-gray-400">
          <p class="font-medium">Belum ada log audit yang cocok</p>
        </div>
      {:else}
        <div class="overflow-x-auto">
          <table class="w-full">
            <thead>
              <tr>
                <th class="table-header px-4 py-3 text-left">Waktu</th>
                <th class="table-header px-4 py-3 text-left">Pengguna</th>
                <th class="table-header px-4 py-3 text-left">Aksi</th>
                <th class="table-header px-4 py-3 text-left">Tabel</th>
                <th class="table-header px-4 py-3 text-left">Record ID</th>
                <th class="table-header px-4 py-3 text-center">Detail</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              {#each filteredLogs as log}
                {@const u = userMap[log.user_id]}
                <tr class="hover:bg-gray-50">
                  <td class="table-cell text-xs text-gray-600 whitespace-nowrap">
                    {formatDateTime(log.created_at)}
                  </td>
                  <td class="table-cell">
                    <p class="text-sm font-medium text-gray-900">{u?.full_name || 'Pengguna'}</p>
                    <p class="text-xs text-gray-500 font-mono">{u?.email || log.user_id || '-'}</p>
                  </td>
                  <td class="table-cell">
                    <span class="badge {actionBadgeClass(log.action)}">{log.action}</span>
                  </td>
                  <td class="table-cell font-mono text-xs text-gray-700">{log.table_name}</td>
                  <td class="table-cell font-mono text-xs text-gray-700">{log.record_id || '-'}</td>
                  <td class="table-cell text-center">
                    <button
                      type="button"
                      onclick={() => (selectedLog = log)}
                      class="btn-secondary btn-sm text-xs"
                    >
                      Lihat Diff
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
{/if}

{#if selectedLog}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (selectedLog = null)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-3xl w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <div>
          <h3 class="text-lg font-bold text-gray-900">Detail Perubahan Audit</h3>
          <p class="text-xs text-gray-500 mt-0.5">
            {selectedLog.action} &bull; <span class="font-mono">{selectedLog.table_name}</span> ({selectedLog.record_id || '-'}) &bull; {formatDateTime(selectedLog.created_at)}
          </p>
        </div>
        <button type="button" onclick={() => (selectedLog = null)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>
      <div class="p-6 grid grid-cols-1 md:grid-cols-2 gap-4">
        <div>
          <h4 class="text-xs font-semibold uppercase tracking-wider text-gray-500 mb-2">Old Data</h4>
          <pre class="p-3 rounded-xl bg-gray-50 border border-gray-200 text-xs font-mono text-gray-800 overflow-x-auto max-h-80">{formatJson(selectedLog.old_data)}</pre>
        </div>
        <div>
          <h4 class="text-xs font-semibold uppercase tracking-wider text-gray-500 mb-2">New Data</h4>
          <pre class="p-3 rounded-xl bg-emerald-50/50 border border-emerald-200 text-xs font-mono text-gray-800 overflow-x-auto max-h-80">{formatJson(selectedLog.new_data)}</pre>
        </div>
      </div>
      <div class="p-4 border-t border-gray-200 flex justify-end">
        <button type="button" onclick={() => (selectedLog = null)} class="btn-secondary">Tutup</button>
      </div>
    </div>
  </div>
{/if}

<script>
  import { onMount } from 'svelte';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser, canAccessPath } from '$lib/auth';
  import { formatDateTime, formatCurrency } from '$lib/utils/helpers';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  let stats = $state({
    patients: 0,
    visitsToday: 0,
    visitsDoneToday: 0,
    queueWaiting: 0,
    revenue: 0,
    paidInvoicesToday: 0,
    unpaidInvoices: 0,
    pendingPrescriptions: 0,
    pendingLabOrders: 0
  });
  let recentVisits = $state([]);
  let profile = $state(null);
  let loading = $state(true);

  function appPath(path) {
    return `${base}${path}`;
  }

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  const todayFormatted = new Date().toLocaleDateString('id-ID', {
    weekday: 'long',
    day: 'numeric',
    month: 'long',
    year: 'numeric'
  });

  const quickActions = [
    {
      href: '/registrasi/tambah',
      title: 'Registrasi Baru',
      desc: 'Daftarkan pasien baru',
      bg: 'bg-emerald-100',
      hover: 'hover:bg-emerald-50',
      text: 'text-emerald-600',
      icon: 'plus'
    },
    {
      href: '/apm',
      title: 'Antrian Mandiri',
      desc: 'Kiosk APM pasien',
      bg: 'bg-blue-100',
      hover: 'hover:bg-blue-50',
      text: 'text-blue-600',
      icon: 'tablet'
    },
    {
      href: '/rawat-jalan',
      title: 'Rawat Jalan / IGD',
      desc: 'Pemeriksaan pasien',
      bg: 'bg-purple-100',
      hover: 'hover:bg-purple-50',
      text: 'text-purple-600',
      icon: 'grid'
    },
    {
      href: '/laboratorium',
      title: 'Laboratorium',
      desc: 'Order & hasil lab',
      bg: 'bg-cyan-100',
      hover: 'hover:bg-cyan-50',
      text: 'text-cyan-600',
      icon: 'flask'
    },
    {
      href: '/farmasi',
      title: 'Farmasi',
      desc: 'Stok & resep obat',
      bg: 'bg-amber-100',
      hover: 'hover:bg-amber-50',
      text: 'text-amber-600',
      icon: 'pill'
    },
    {
      href: '/kasir',
      title: 'Kasir / Billing',
      desc: 'Tagihan & pembayaran',
      bg: 'bg-rose-100',
      hover: 'hover:bg-rose-50',
      text: 'text-rose-600',
      icon: 'receipt'
    }
  ];

  const visibleQuickActions = $derived(
    quickActions.filter((a) => !profile?.role || canAccessPath(profile.role, a.href))
  );

  onMount(async () => {
    try {
      const today = getLocalDateString();
      const startOfToday = new Date(`${today}T00:00:00`).toISOString();
      const endOfToday = new Date(`${today}T23:59:59.999`).toISOString();

      const [
        currentUser,
        patientsRes,
        visitsRes,
        visitsDoneRes,
        queueRes,
        billsRes,
        unpaidRes,
        prescRes,
        labRes,
        recentRes
      ] = await Promise.all([
        getCurrentUser(),
        supabase.from('patients').select('patient_id', { count: 'exact', head: true }),
        supabase
          .from('patient_visitations')
          .select('visit_id', { count: 'exact', head: true })
          .gte('visit_date', startOfToday)
          .lte('visit_date', endOfToday),
        supabase
          .from('patient_visitations')
          .select('visit_id', { count: 'exact', head: true })
          .gte('visit_date', startOfToday)
          .lte('visit_date', endOfToday)
          .eq('status_periksa', '1'),
        supabase
          .from('queue_numbers')
          .select('id', { count: 'exact', head: true })
          .eq('queue_date', today)
          .eq('status', 'waiting'),
        supabase
          .from('billing_invoices')
          .select('net_amount')
          .eq('status', 'paid')
          .gte('paid_at', startOfToday)
          .lte('paid_at', endOfToday),
        supabase
          .from('billing_invoices')
          .select('invoice_id', { count: 'exact', head: true })
          .eq('status', 'unpaid'),
        supabase
          .from('prescriptions')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'pending'),
        supabase
          .from('lab_orders')
          .select('id', { count: 'exact', head: true })
          .in('status', ['ordered', 'in_progress']),
        supabase
          .from('patient_visitations')
          .select('*, patients(full_name, no_rm, nik), clinics(name)')
          .order('visit_date', { ascending: false })
          .limit(10)
      ]);

      profile = currentUser?.profile || null;
      stats.patients = patientsRes.count || 0;
      stats.visitsToday = visitsRes.count || 0;
      stats.visitsDoneToday = visitsDoneRes.count || 0;
      stats.queueWaiting = queueRes.count || 0;
      stats.paidInvoicesToday = billsRes.data?.length || 0;
      stats.revenue = billsRes.data?.reduce((sum, b) => sum + (b.net_amount || 0), 0) || 0;
      stats.unpaidInvoices = unpaidRes.count || 0;
      stats.pendingPrescriptions = prescRes.count || 0;
      stats.pendingLabOrders = labRes.count || 0;
      recentVisits = recentRes.data || [];
    } catch (e) {
      console.error('Dashboard error:', e);
    } finally {
      loading = false;
    }
  });
</script>

<svelte:head>
  <title>Dashboard - SMARTHEALTH</title>
</svelte:head>

{#if loading}
  <div class="flex items-center justify-center h-64">
    <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
  </div>
{:else}
  <div class="space-y-6">
    <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2">
      <div>
        <h1 class="text-2xl font-bold text-gray-900">Dashboard</h1>
        <p class="text-sm text-gray-500 mt-1">
          Ringkasan aktivitas {profile?.puskesmas?.name || 'Puskesmas'} • {todayFormatted}
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2 text-xs">
        <span class="px-3 py-1.5 rounded-lg bg-amber-50 border border-amber-200 text-amber-700 font-medium">
          Resep Pending: {stats.pendingPrescriptions}
        </span>
        <span class="px-3 py-1.5 rounded-lg bg-cyan-50 border border-cyan-200 text-cyan-700 font-medium">
          Order Lab Aktif: {stats.pendingLabOrders}
        </span>
        <span class="px-3 py-1.5 rounded-lg bg-rose-50 border border-rose-200 text-rose-700 font-medium">
          Tagihan Belum Bayar: {stats.unpaidInvoices}
        </span>
      </div>
    </div>

    <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
      <div class="card">
        <div class="flex items-center gap-4">
          <div class="w-12 h-12 bg-blue-100 rounded-xl flex items-center justify-center flex-shrink-0">
            <svg class="w-6 h-6 text-blue-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M16 7a4 4 0 11-8 0 4 4 0 018 0zM12 14a7 7 0 00-7 7h14a7 7 0 00-7-7z" />
            </svg>
          </div>
          <div>
            <p class="text-sm text-gray-500">Total Pasien Terdaftar</p>
            <p class="text-2xl font-bold text-gray-900">{stats.patients}</p>
            <p class="text-xs text-gray-400 mt-0.5">Rekam medis aktif</p>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="flex items-center gap-4">
          <div class="w-12 h-12 bg-emerald-100 rounded-xl flex items-center justify-center flex-shrink-0">
            <svg class="w-6 h-6 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M9 12h6m-6 4h6m2 5H7a2 2 0 01-2-2V5a2 2 0 012-2h5.586a1 1 0 01.707.293l5.414 5.414a1 1 0 01.293.707V19a2 2 0 01-2 2z" />
            </svg>
          </div>
          <div>
            <p class="text-sm text-gray-500">Kunjungan Hari Ini</p>
            <p class="text-2xl font-bold text-gray-900">{stats.visitsToday}</p>
            <p class="text-xs text-emerald-600 mt-0.5">{stats.visitsDoneToday} selesai diperiksa</p>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="flex items-center gap-4">
          <div class="w-12 h-12 bg-amber-100 rounded-xl flex items-center justify-center flex-shrink-0">
            <svg class="w-6 h-6 text-amber-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M12 6v6h4.5m4.5 0a9 9 0 11-18 0 9 9 0 0118 0z" />
            </svg>
          </div>
          <div>
            <p class="text-sm text-gray-500">Antrian Menunggu Hari Ini</p>
            <p class="text-2xl font-bold text-gray-900">{stats.queueWaiting}</p>
            <p class="text-xs text-amber-600 mt-0.5">Belum dipanggil di poli</p>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="flex items-center gap-4">
          <div class="w-12 h-12 bg-purple-100 rounded-xl flex items-center justify-center flex-shrink-0">
            <svg class="w-6 h-6 text-purple-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 18.75a60.07 60.07 0 0115.797 2.101c.727.198 1.453-.342 1.453-1.096V18.75M3.75 4.5v.75A.75.75 0 013 6h-.75m0 0v-.375c0-.621.504-1.125 1.125-1.125H20.25M2.25 6v9m18-10.5v.75c0 .414.336.75.75.75h.75m-1.5-1.5h.375c.621 0 1.125.504 1.125 1.125v9.75c0 .621-.504 1.125-1.125 1.125h-.375m1.5-1.5H21a.75.75 0 00-.75.75v.75m0 0H3.75m0 0h-.375a1.125 1.125 0 01-1.125-1.125V15m1.5 1.5v-.75A.75.75 0 003 15h-.75M15 10.5a3 3 0 11-6 0 3 3 0 016 0zm3 0h.008v.008H18V10.5zm-12 0h.008v.008H6V10.5z" />
            </svg>
          </div>
          <div>
            <p class="text-sm text-gray-500">Pendapatan Hari Ini</p>
            <p class="text-2xl font-bold text-gray-900">{formatCurrency(stats.revenue)}</p>
            <p class="text-xs text-purple-600 mt-0.5">{stats.paidInvoicesToday} transaksi lunas</p>
          </div>
        </div>
      </div>
    </div>

    <div class="grid grid-cols-1 lg:grid-cols-3 gap-6">
      <div class="lg:col-span-2 card">
        <div class="flex items-center justify-between mb-4">
          <h2 class="text-lg font-semibold text-gray-900">Kunjungan Terakhir</h2>
          <span class="text-xs text-gray-400">10 kunjungan terbaru</span>
        </div>
        {#if recentVisits.length === 0}
          <div class="text-center py-8 text-gray-400">
            <p>Belum ada kunjungan tercatat</p>
          </div>
        {:else}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">ID Kunjungan</th>
                  <th class="table-header px-4 py-3 text-left">No. Antrian</th>
                  <th class="table-header px-4 py-3 text-left">Tanggal</th>
                  <th class="table-header px-4 py-3 text-left">NIK</th>
                  <th class="table-header px-4 py-3 text-left">Nama Pasien</th>
                  <th class="table-header px-4 py-3 text-left">Poli</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each recentVisits as visit}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell">
                      <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                        {visit.visit_id}
                      </span>
                    </td>
                    <td class="table-cell">
                      <QueueBadge queueNumber={visit.queue_number} />
                    </td>
                    <td class="table-cell text-xs text-gray-600 whitespace-nowrap">{formatDateTime(visit.visit_date)}</td>
                    <td class="table-cell font-mono text-xs text-gray-600">{visit.patients?.nik || '-'}</td>
                    <td class="table-cell font-medium">{visit.patients?.full_name || '-'}</td>
                    <td class="table-cell">{visit.clinics?.name || '-'}</td>
                    <td class="table-cell">
                      {#if visit.status_periksa === '1'}
                        <span class="badge badge-success">Selesai</span>
                      {:else}
                        <span class="badge badge-warning">Menunggu</span>
                      {/if}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>
        {/if}
      </div>

      <div class="card">
        <h2 class="text-lg font-semibold text-gray-900 mb-4">Akses Cepat</h2>
        <div class="space-y-2.5">
          {#each visibleQuickActions as action}
            <a href={appPath(action.href)} class="flex items-center gap-3 p-3 rounded-lg {action.hover} transition-colors">
              <div class="w-10 h-10 {action.bg} rounded-lg flex items-center justify-center flex-shrink-0">
                {#if action.icon === 'plus'}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                  </svg>
                {:else if action.icon === 'tablet'}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M10.5 19.5h3m-6.75 2.25h10.5a2.25 2.25 0 0 0 2.25-2.25v-15a2.25 2.25 0 0 0-2.25-2.25H6.75A2.25 2.25 0 0 0 4.5 4.5v15a2.25 2.25 0 0 0 2.25 2.25Z" />
                  </svg>
                {:else if action.icon === 'grid'}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6A2.25 2.25 0 016 3.75h2.25A2.25 2.25 0 0110.5 6v2.25a2.25 2.25 0 01-2.25 2.25H6a2.25 2.25 0 01-2.25-2.25V6z" />
                  </svg>
                {:else if action.icon === 'flask'}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M9.75 3.104v5.714a2.25 2.25 0 01-.659 1.591L5 14.5M9.75 3.104c-.251.023-.501.05-.75.082m.75-.082a24.301 24.301 0 014.5 0m0 0v5.714c0 .597.237 1.17.659 1.591L19.8 15.3" />
                  </svg>
                {:else if action.icon === 'pill'}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 00-3.375-3.375h-1.5A1.125 1.125 0 0113.5 7.125v-1.5a3.375 3.375 0 00-3.375-3.375H8.25m0 12.75h7.5m-7.5 3H12" />
                  </svg>
                {:else}
                  <svg class="w-5 h-5 {action.text}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 18.75a60.07 60.07 0 0115.797 2.101c.727.198 1.453-.342 1.453-1.096V18.75" />
                  </svg>
                {/if}
              </div>
              <div>
                <p class="text-sm font-medium text-gray-900">{action.title}</p>
                <p class="text-xs text-gray-500">{action.desc}</p>
              </div>
            </a>
          {/each}
        </div>
      </div>
    </div>
  </div>
{/if}

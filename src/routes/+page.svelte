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
      desc: 'Daftar kunjungan',
      color: 'text-indigo-600',
      bg: 'bg-indigo-50',
      icon: 'plus'
    },
    {
      href: '/apm',
      title: 'Kiosk APM',
      desc: 'Antrian mandiri',
      color: 'text-blue-600',
      bg: 'bg-blue-50',
      icon: 'tablet'
    },
    {
      href: '/igd',
      title: 'IGD / Darurat',
      desc: 'Triase & emergensi',
      color: 'text-red-600',
      bg: 'bg-red-50',
      icon: 'siren'
    },
    {
      href: '/rawat-jalan',
      title: 'Rawat Jalan',
      desc: 'Poli & pemeriksaan',
      color: 'text-emerald-600',
      bg: 'bg-emerald-50',
      icon: 'grid'
    },
    {
      href: '/laboratorium',
      title: 'Laboratorium',
      desc: 'Order & hasil lab',
      color: 'text-cyan-600',
      bg: 'bg-cyan-50',
      icon: 'flask'
    },
    {
      href: '/radiologi',
      title: 'Radiologi',
      desc: 'Rontgen, USG & EKG',
      color: 'text-sky-600',
      bg: 'bg-sky-50',
      icon: 'scan'
    },
    {
      href: '/farmasi',
      title: 'Farmasi',
      desc: 'Resep & stok obat',
      color: 'text-amber-600',
      bg: 'bg-amber-50',
      icon: 'pill'
    },
    {
      href: '/kasir',
      title: 'Kasir / Billing',
      desc: 'Tagihan & bayar',
      color: 'text-rose-600',
      bg: 'bg-rose-50',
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
    <div class="w-8 h-8 border-4 border-primary-100 border-t-primary-600 rounded-full animate-spin"></div>
  </div>
{:else}
  <div class="space-y-6">
    <!-- Page Header (DropX Style) -->
    <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
      <div>
        <h1 class="text-xl sm:text-2xl font-bold tracking-tight text-gray-900">Dashboard</h1>
        <p class="text-xs sm:text-sm text-gray-500 mt-1">
          Ringkasan operasional {profile?.puskesmas?.name || 'Puskesmas'} &bull; {todayFormatted}
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <span class="badge badge-warning">Resep Pending: {stats.pendingPrescriptions}</span>
        <span class="badge badge-info">Order Lab: {stats.pendingLabOrders}</span>
        <span class="badge badge-danger">Belum Bayar: {stats.unpaidInvoices}</span>
      </div>
    </div>

    <!-- 4 DropX Gradient Metric Cards -->
    <div class="stagger grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
      <div class="gradient-primary relative overflow-hidden rounded-xl p-5 text-white shadow-card animate-fade-in-up">
        <div class="absolute -right-3 -top-3 h-20 w-20 rounded-full bg-white/10"></div>
        <div class="absolute -bottom-4 -right-4 h-24 w-24 rounded-full bg-white/5"></div>
        <div class="relative">
          <div class="flex items-center justify-between">
            <p class="text-xs font-medium text-white/80">Total Pasien Terdaftar</p>
            <div class="flex h-8 w-8 items-center justify-center rounded-lg bg-white/15">
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M16 7a4 4 0 11-8 0 4 4 0 018 0zM12 14a7 7 0 00-7 7h14a7 7 0 00-7-7z" />
              </svg>
            </div>
          </div>
          <p class="mt-2 text-2xl font-bold">{stats.patients}</p>
          <p class="mt-1.5 text-xs text-white/75">Rekam medis aktif terdaftar</p>
        </div>
      </div>

      <div class="gradient-success relative overflow-hidden rounded-xl p-5 text-white shadow-card animate-fade-in-up">
        <div class="absolute -right-3 -top-3 h-20 w-20 rounded-full bg-white/10"></div>
        <div class="absolute -bottom-4 -right-4 h-24 w-24 rounded-full bg-white/5"></div>
        <div class="relative">
          <div class="flex items-center justify-between">
            <p class="text-xs font-medium text-white/80">Kunjungan Hari Ini</p>
            <div class="flex h-8 w-8 items-center justify-center rounded-lg bg-white/15">
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M9 12h6m-6 4h6m2 5H7a2 2 0 01-2-2V5a2 2 0 012-2h5.586a1 1 0 01.707.293l5.414 5.414a1 1 0 01.293.707V19a2 2 0 01-2 2z" />
              </svg>
            </div>
          </div>
          <p class="mt-2 text-2xl font-bold">{stats.visitsToday}</p>
          <p class="mt-1.5 text-xs text-white/75">
            <span class="font-semibold text-white">{stats.visitsDoneToday}</span> selesai diperiksa
          </p>
        </div>
      </div>

      <div class="gradient-ocean relative overflow-hidden rounded-xl p-5 text-white shadow-card animate-fade-in-up">
        <div class="absolute -right-3 -top-3 h-20 w-20 rounded-full bg-white/10"></div>
        <div class="absolute -bottom-4 -right-4 h-24 w-24 rounded-full bg-white/5"></div>
        <div class="relative">
          <div class="flex items-center justify-between">
            <p class="text-xs font-medium text-white/80">Antrian Menunggu</p>
            <div class="flex h-8 w-8 items-center justify-center rounded-lg bg-white/15">
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M12 6v6h4.5m4.5 0a9 9 0 11-18 0 9 9 0 0118 0z" />
              </svg>
            </div>
          </div>
          <p class="mt-2 text-2xl font-bold">{stats.queueWaiting}</p>
          <p class="mt-1.5 text-xs text-white/75">Antrian aktif hari ini</p>
        </div>
      </div>

      <div class="gradient-sunset relative overflow-hidden rounded-xl p-5 text-white shadow-card animate-fade-in-up">
        <div class="absolute -right-3 -top-3 h-20 w-20 rounded-full bg-white/10"></div>
        <div class="absolute -bottom-4 -right-4 h-24 w-24 rounded-full bg-white/5"></div>
        <div class="relative">
          <div class="flex items-center justify-between">
            <p class="text-xs font-medium text-white/80">Pendapatan Hari Ini</p>
            <div class="flex h-8 w-8 items-center justify-center rounded-lg bg-white/15">
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M2.25 18.75a60.07 60.07 0 0115.797 2.101c.727.198 1.453-.342 1.453-1.096V18.75M3.75 4.5v.75A.75.75 0 013 6h-.75m0 0v-.375c0-.621.504-1.125 1.125-1.125H20.25M2.25 6v9m18-10.5v.75c0 .414.336.75.75.75h.75m-1.5-1.5h.375c.621 0 1.125.504 1.125 1.125v9.75c0 .621-.504 1.125-1.125 1.125h-.375" />
              </svg>
            </div>
          </div>
          <p class="mt-2 text-2xl font-bold truncate">{formatCurrency(stats.revenue)}</p>
          <p class="mt-1.5 text-xs text-white/75">
            <span class="font-semibold text-white">{stats.paidInvoicesToday}</span> transaksi lunas hari ini
          </p>
        </div>
      </div>
    </div>

    <!-- Quick Navigation Grid (DropX Centered Tile Hub) -->
    <div class="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-8 gap-3">
      {#each visibleQuickActions as action}
        <a
          href={appPath(action.href)}
          class="group bg-white rounded-xl border border-gray-200/80 shadow-card p-4 flex flex-col items-center text-center gap-2 transition-all duration-150 hover:shadow-dropdown hover:border-primary-200"
        >
          <div class="w-10 h-10 rounded-lg {action.bg} {action.color} flex items-center justify-center transition-transform group-hover:scale-110">
            {#if action.icon === 'plus'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" /></svg>
            {:else if action.icon === 'tablet'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M10.5 19.5h3m-6.75 2.25h10.5a2.25 2.25 0 0 0 2.25-2.25v-15a2.25 2.25 0 0 0-2.25-2.25H6.75A2.25 2.25 0 0 0 4.5 4.5v15a2.25 2.25 0 0 0 2.25 2.25Z" /></svg>
            {:else if action.icon === 'siren'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M12 9v3.75m0-10.036A11.959 11.959 0 0 1 3.598 6 11.99 11.99 0 0 0 3 9.75c0 5.592 3.824 10.29 9 11.622 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.57-.598-3.75h-.152c-3.196 0-6.1-1.25-8.25-3.286ZM12 15.75h.007v.008H12v-.008Z" /></svg>
            {:else if action.icon === 'grid'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6A2.25 2.25 0 016 3.75h2.25A2.25 2.25 0 0110.5 6v2.25a2.25 2.25 0 01-2.25 2.25H6a2.25 2.25 0 01-2.25-2.25V6z" /></svg>
            {:else if action.icon === 'flask'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M9.75 3.104v5.714a2.25 2.25 0 01-.659 1.591L5 14.5M9.75 3.104c-.251.023-.501.05-.75.082m.75-.082a24.301 24.301 0 014.5 0m0 0v5.714c0 .597.237 1.17.659 1.591L19.8 15.3" /></svg>
            {:else if action.icon === 'scan'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M7.5 3.75H6A2.25 2.25 0 0 0 3.75 6v1.5M16.5 3.75H18A2.25 2.25 0 0 1 20.25 6v1.5m0 9V18A2.25 2.25 0 0 1 18 20.25h-1.5m-9 0H6A2.25 2.25 0 0 1 3.75 18v-1.5M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z" /></svg>
            {:else if action.icon === 'pill'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M19.5 12c0-1.232-.046-2.453-.138-3.662a4.006 4.006 0 00-3.7-3.7 48.678 48.678 0 00-7.324 0 4.006 4.006 0 00-3.7 3.7c-.017.22-.032.441-.046.662M19.5 12l3-3m-3 3l-3-3m-12 3c0 1.232.046 2.453.138 3.662a4.006 4.006 0 003.7 3.7 48.656 48.656 0 007.324 0 4.006 4.006 0 003.7-3.7" /></svg>
            {:else if action.icon === 'receipt'}
              <svg class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 00-3.375-3.375h-1.5A1.125 1.125 0 0113.5 7.125v-1.5a3.375 3.375 0 00-3.375-3.375H8.25m2.25 0H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 00-9-9z" /></svg>
            {/if}
          </div>
          <p class="text-xs font-semibold text-gray-800">{action.title}</p>
          <p class="text-2xs text-gray-400">{action.desc}</p>
        </a>
      {/each}
    </div>

    <!-- Bottom Grid: Recent Visits + Operational Queue -->
    <div class="grid grid-cols-1 lg:grid-cols-7 gap-6">
      <div class="lg:col-span-5 card">
        <div class="flex items-center justify-between gap-2 mb-4">
          <div>
            <h2 class="text-sm sm:text-base font-semibold text-gray-900">Kunjungan Terakhir</h2>
            <p class="text-xs text-gray-400">10 pendaftaran & pemeriksaan terbaru</p>
          </div>
          <a href={appPath('/registrasi')} class="text-xs font-semibold text-primary-600 hover:text-primary-700 whitespace-nowrap">
            Semua kunjungan &rarr;
          </a>
        </div>

        {#if recentVisits.length === 0}
          <div class="text-center py-10 text-gray-400 text-sm">
            Belum ada kunjungan tercatat
          </div>
        {:else}
          <div class="overflow-x-auto -mx-4 sm:mx-0">
            <div class="inline-block min-w-full align-middle px-4 sm:px-0">
              <table class="w-full">
                <thead>
                  <tr>
                    <th class="table-header px-3 py-2.5 text-left">ID Kunjungan</th>
                    <th class="table-header px-3 py-2.5 text-left">Antrean</th>
                    <th class="table-header px-3 py-2.5 text-left">Waktu</th>
                    <th class="table-header px-3 py-2.5 text-left">Pasien</th>
                    <th class="table-header px-3 py-2.5 text-left">Poli</th>
                    <th class="table-header px-3 py-2.5 text-left">Status</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  {#each recentVisits as visit}
                    <tr class="hover:bg-gray-50/70 transition-colors">
                      <td class="table-cell whitespace-nowrap">
                        <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                          {visit.visit_id}
                        </span>
                      </td>
                      <td class="table-cell whitespace-nowrap">
                        <QueueBadge queueNumber={visit.queue_number} />
                      </td>
                      <td class="table-cell text-xs text-gray-500 whitespace-nowrap">{formatDateTime(visit.visit_date)}</td>
                      <td class="table-cell">
                        <p class="font-medium text-gray-900 whitespace-nowrap">{visit.patients?.full_name || '-'}</p>
                        <p class="font-mono text-2xs text-gray-400">{visit.patients?.nik || visit.patients?.no_rm || '-'}</p>
                      </td>
                      <td class="table-cell whitespace-nowrap text-xs font-medium text-gray-600">{visit.clinics?.name || '-'}</td>
                      <td class="table-cell whitespace-nowrap">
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
          </div>
        {/if}
      </div>

      <div class="lg:col-span-2 card flex flex-col justify-between">
        <div>
          <h2 class="text-sm sm:text-base font-semibold text-gray-900">Ringkasan Unit</h2>
          <p class="text-xs text-gray-400 mt-0.5 mb-4">Antrean pekerjaan lintas layanan</p>

          <div class="space-y-3">
            <a href={appPath('/rawat-jalan')} class="flex items-center justify-between p-3 rounded-lg bg-gray-50 hover:bg-primary-50/60 transition-colors">
              <div>
                <p class="text-xs font-semibold text-gray-800">Antrian Poli</p>
                <p class="text-2xs text-gray-500">Menunggu pemeriksaan</p>
              </div>
              <span class="badge badge-info">{stats.queueWaiting}</span>
            </a>

            <a href={appPath('/laboratorium')} class="flex items-center justify-between p-3 rounded-lg bg-gray-50 hover:bg-primary-50/60 transition-colors">
              <div>
                <p class="text-xs font-semibold text-gray-800">Order Laboratorium</p>
                <p class="text-2xs text-gray-500">Order aktif / proses</p>
              </div>
              <span class="badge badge-info">{stats.pendingLabOrders}</span>
            </a>

            <a href={appPath('/farmasi')} class="flex items-center justify-between p-3 rounded-lg bg-gray-50 hover:bg-primary-50/60 transition-colors">
              <div>
                <p class="text-xs font-semibold text-gray-800">Resep Farmasi</p>
                <p class="text-2xs text-gray-500">Menunggu dispensasi</p>
              </div>
              <span class="badge badge-warning">{stats.pendingPrescriptions}</span>
            </a>

            <a href={appPath('/kasir')} class="flex items-center justify-between p-3 rounded-lg bg-gray-50 hover:bg-primary-50/60 transition-colors">
              <div>
                <p class="text-xs font-semibold text-gray-800">Tagihan Kasir</p>
                <p class="text-2xs text-gray-500">Belum lunas</p>
              </div>
              <span class="badge badge-danger">{stats.unpaidInvoices}</span>
            </a>
          </div>
        </div>

        {#if canAccessPath(profile?.role, '/laporan')}
          <a href={appPath('/laporan')} class="btn-primary w-full mt-5">
            Buka Laporan & Statistik
          </a>
        {/if}
      </div>
    </div>
  </div>
{/if}

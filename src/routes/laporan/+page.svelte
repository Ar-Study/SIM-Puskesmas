<script>
  import { onMount, onDestroy } from 'svelte';
  import Chart from 'chart.js/auto';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser } from '$lib/auth';
  import { formatDate, formatDateTime, formatCurrency } from '$lib/utils/helpers';
  import { LB1_AGE_GROUPS, aggregateLB1, aggregateLB4, buildLB1Csv, buildLB4Csv } from '$lib/utils/sp3Reports';
  import jsPDF from 'jspdf';
  import autoTable from 'jspdf-autotable';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  const today = new Date().toISOString().split('T')[0];
  const monthStart = new Date(new Date().getFullYear(), new Date().getMonth(), 1).toISOString().split('T')[0];

  let profile = $state(null);
  let activeTab = $state('kunjungan');
  let startDate = $state(monthStart);
  let endDate = $state(today);
  let loading = $state(true);

  let visitsData = $state([]);
  let newPatientsCount = $state(0);
  let diagnosisRanking = $state([]);
  let drugRanking = $state([]);
  let prescriptionsCount = $state({ total: 0, dispensed: 0, pending: 0 });
  let treatmentSummary = $state([]);
  let invoicesData = $state([]);
  let lb1Rows = $state([]);
  let lb4Summary = $state(aggregateLB4([], [], [], []));

  let chartCanvas = $state(null);
  let chartInstance = null;

  const tabs = [
    { id: 'kunjungan', label: 'Kunjungan' },
    { id: 'penyakit', label: '10 Besar Penyakit' },
    { id: 'farmasi', label: 'Farmasi / Obat' },
    { id: 'pendapatan', label: 'Tindakan & Pendapatan' },
    { id: 'lb1', label: 'LB1 (Kesakitan)' },
    { id: 'lb4', label: 'LB4 (Kegiatan Puskesmas)' }
  ];

  const kpi = $derived.by(() => {
    const totalVisits = visitsData.length;
    const paidInvoices = invoicesData.filter(inv => inv.status === 'paid');
    const generalRevenue = paidInvoices
      .filter(inv => {
        const payorType = inv.patient_visitations?.payors?.type;
        return !payorType || payorType === 'umum';
      })
      .reduce((sum, inv) => sum + Number(inv.net_amount || 0), 0);
    const totalRevenue = paidInvoices.reduce((sum, inv) => sum + Number(inv.net_amount || 0), 0);

    return {
      totalVisits,
      rajalVisits: visitsData.filter(v => v.visit_type === 'rawat_jalan').length,
      igdVisits: visitsData.filter(v => v.visit_type === 'igd').length,
      ranapVisits: visitsData.filter(v => v.visit_type === 'rawat_inap').length,
      newPatients: newPatientsCount,
      totalPrescriptions: prescriptionsCount.total,
      dispensedPrescriptions: prescriptionsCount.dispensed,
      generalRevenue,
      totalRevenue
    };
  });

  const puskesmasInfo = $derived(profile?.puskesmas || {});

  async function loadReports() {
    loading = true;
    try {
      const startIso = new Date(`${startDate}T00:00:00`).toISOString();
      const endIso = new Date(`${endDate}T23:59:59.999`).toISOString();

      const [
        visitsRes,
        patientsRes,
        diagRes,
        rxRes,
        billsRes,
        invoicesRes,
        labRes,
        radRes,
        admRes,
        referralRes
      ] = await Promise.all([
        supabase
          .from('patient_visitations')
          .select(`
            visit_id,
            queue_number,
            visit_date,
            visit_type,
            status_periksa,
            patients(full_name, no_rm),
            clinics(name),
            employees(full_name),
            payors(name, type)
          `)
          .gte('visit_date', startIso)
          .lte('visit_date', endIso)
          .order('visit_date', { ascending: false }),

        supabase
          .from('patients')
          .select('patient_id', { count: 'exact', head: true })
          .gte('created_at', startIso)
          .lte('created_at', endIso),

        supabase
          .from('patient_diagnoses')
          .select(`
            id,
            diagnoses(code, name, category),
            patient_visitations!inner(
              visit_date,
              patients(date_of_birth, gender)
            )
          `)
          .gte('patient_visitations.visit_date', startIso)
          .lte('patient_visitations.visit_date', endIso),

        supabase
          .from('prescriptions')
          .select(`
            id,
            status,
            created_at,
            prescription_items(
              quantity,
              total_price,
              drugs(drug_id, name, unit, category)
            )
          `)
          .gte('created_at', startIso)
          .lte('created_at', endIso),

        supabase
          .from('treatment_bills')
          .select(`
            id,
            quantity,
            amount,
            description,
            tariffs(name, category),
            patient_visitations!inner(visit_id, visit_date)
          `)
          .gte('patient_visitations.visit_date', startIso)
          .lte('patient_visitations.visit_date', endIso),

        supabase
          .from('billing_invoices')
          .select(`
            invoice_id,
            visit_id,
            total_amount,
            discount,
            net_amount,
            payment_method,
            status,
            paid_at,
            created_at,
            patient_visitations!inner(
              visit_id,
              queue_number,
              visit_date,
              patients(full_name, no_rm),
              clinics(name),
              payors(name, type)
            )
          `)
          .gte('patient_visitations.visit_date', startIso)
          .lte('patient_visitations.visit_date', endIso)
          .order('created_at', { ascending: false }),

        supabase
          .from('lab_orders')
          .select('id, order_date, status')
          .gte('order_date', startIso)
          .lte('order_date', endIso)
          .neq('status', 'cancelled'),

        supabase
          .from('radiology_orders')
          .select('id, order_date, status')
          .gte('order_date', startIso)
          .lte('order_date', endIso)
          .neq('status', 'cancelled'),

        supabase
          .from('inpatient_admissions')
          .select('admission_id, admission_date, discharge_condition')
          .gte('admission_date', startIso)
          .lte('admission_date', endIso),

        Promise.resolve(
          supabase
            .from('medical_letters')
            .select('id, letter_type, issued_at')
            .eq('letter_type', 'rujukan')
            .gte('issued_at', startIso)
            .lte('issued_at', endIso)
        ).catch(() => ({ data: [] }))
      ]);

      visitsData = visitsRes.data || [];
      newPatientsCount = patientsRes.count || 0;

      lb1Rows = aggregateLB1(diagRes.data || []);
      lb4Summary = aggregateLB4(
        visitsData,
        labRes.data || [],
        radRes.data || [],
        admRes.data || [],
        referralRes?.data || []
      );

      // Aggregate Top 10 Diagnoses
      const diagMap = new Map();
      for (const row of diagRes.data || []) {
        const code = row.diagnoses?.code || 'LAINNYA';
        const name = row.diagnoses?.name || 'Tidak diketahui';
        const category = row.diagnoses?.category || '-';
        const key = `${code}::${name}`;
        const prev = diagMap.get(key) || { code, name, category, count: 0 };
        prev.count += 1;
        diagMap.set(key, prev);
      }
      diagnosisRanking = Array.from(diagMap.values())
        .sort((a, b) => b.count - a.count)
        .slice(0, 10);

      // Aggregate Pharmacy / Drugs
      const rxList = rxRes.data || [];
      prescriptionsCount = {
        total: rxList.length,
        dispensed: rxList.filter(r => r.status === 'dispensed').length,
        pending: rxList.filter(r => r.status === 'pending').length
      };
      const drugMap = new Map();
      for (const rx of rxList) {
        if (rx.status === 'cancelled') continue;
        for (const item of rx.prescription_items || []) {
          const drugName = item.drugs?.name || 'Obat';
          const unit = item.drugs?.unit || '-';
          const category = item.drugs?.category || '-';
          const key = `${drugName}::${unit}`;
          const prev = drugMap.get(key) || { name: drugName, unit, category, rxCount: 0, totalQty: 0, totalValue: 0 };
          prev.rxCount += 1;
          prev.totalQty += Number(item.quantity || 0);
          prev.totalValue += Number(item.total_price || 0);
          drugMap.set(key, prev);
        }
      }
      drugRanking = Array.from(drugMap.values()).sort((a, b) => b.totalQty - a.totalQty);

      // Aggregate Treatment Bills
      const billMap = new Map();
      for (const bill of billsRes.data || []) {
        const name = bill.description || bill.tariffs?.name || 'Tindakan';
        const category = bill.tariffs?.category || 'Umum';
        const key = `${name}::${category}`;
        const prev = billMap.get(key) || { name, category, count: 0, totalQty: 0, totalAmount: 0 };
        prev.count += 1;
        prev.totalQty += Number(bill.quantity || 1);
        prev.totalAmount += Number(bill.amount || 0);
        billMap.set(key, prev);
      }
      treatmentSummary = Array.from(billMap.values()).sort((a, b) => b.totalAmount - a.totalAmount);

      invoicesData = invoicesRes.data || [];
    } catch (e) {
      console.error('Gagal memuat laporan:', e);
    } finally {
      loading = false;
    }
  }

  function buildChart() {
    if (!chartCanvas || loading) return;
    if (chartInstance) {
      chartInstance.destroy();
      chartInstance = null;
    }

    let config = null;

    if (activeTab === 'kunjungan') {
      const byDay = new Map();
      for (const v of visitsData) {
        const d = (v.visit_date || '').split('T')[0];
        if (!d) continue;
        byDay.set(d, (byDay.get(d) || 0) + 1);
      }
      const sortedDays = Array.from(byDay.keys()).sort();
      config = {
        type: 'bar',
        data: {
          labels: sortedDays.map(d => formatDate(d)),
          datasets: [{
            label: 'Jumlah Kunjungan',
            data: sortedDays.map(d => byDay.get(d)),
            backgroundColor: 'rgba(16, 185, 129, 0.75)',
            borderColor: '#059669',
            borderWidth: 1,
            borderRadius: 6
          }]
        },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: { legend: { display: false } },
          scales: { y: { beginAtZero: true, ticks: { precision: 0 } } }
        }
      };
    } else if (activeTab === 'penyakit') {
      config = {
        type: 'bar',
        data: {
          labels: diagnosisRanking.map(d => `${d.code} - ${d.name.slice(0, 26)}${d.name.length > 26 ? '...' : ''}`),
          datasets: [{
            label: 'Jumlah Kasus',
            data: diagnosisRanking.map(d => d.count),
            backgroundColor: 'rgba(239, 68, 68, 0.75)',
            borderColor: '#dc2626',
            borderWidth: 1,
            borderRadius: 6
          }]
        },
        options: {
          indexAxis: 'y',
          responsive: true,
          maintainAspectRatio: false,
          plugins: { legend: { display: false } },
          scales: { x: { beginAtZero: true, ticks: { precision: 0 } } }
        }
      };
    } else if (activeTab === 'farmasi') {
      const top10Drugs = drugRanking.slice(0, 10);
      config = {
        type: 'bar',
        data: {
          labels: top10Drugs.map(d => `${d.name.slice(0, 22)}${d.name.length > 22 ? '...' : ''}`),
          datasets: [{
            label: 'Total Unit Keluar',
            data: top10Drugs.map(d => d.totalQty),
            backgroundColor: 'rgba(59, 130, 246, 0.75)',
            borderColor: '#2563eb',
            borderWidth: 1,
            borderRadius: 6
          }]
        },
        options: {
          indexAxis: 'y',
          responsive: true,
          maintainAspectRatio: false,
          plugins: { legend: { display: false } },
          scales: { x: { beginAtZero: true, ticks: { precision: 0 } } }
        }
      };
    } else if (activeTab === 'pendapatan') {
      const byCategory = new Map();
      for (const item of treatmentSummary) {
        const cat = item.category || 'Lainnya';
        byCategory.set(cat, (byCategory.get(cat) || 0) + item.totalAmount);
      }
      const categories = Array.from(byCategory.entries()).sort((a, b) => b[1] - a[1]);
      config = {
        type: 'bar',
        data: {
          labels: categories.map(([cat]) => cat),
          datasets: [{
            label: 'Nominal Tindakan (Rp)',
            data: categories.map(([, val]) => val),
            backgroundColor: 'rgba(139, 92, 246, 0.75)',
            borderColor: '#7c3aed',
            borderWidth: 1,
            borderRadius: 6
          }]
        },
        options: {
          responsive: true,
          maintainAspectRatio: false,
          plugins: { legend: { display: false } },
          scales: { y: { beginAtZero: true } }
        }
      };
    }

    if (config) {
      chartInstance = new Chart(chartCanvas, config);
    }
  }

  $effect(() => {
    const _tab = activeTab;
    const _loading = loading;
    const _canvas = chartCanvas;
    if (_canvas && !_loading) {
      buildChart();
    }
  });

  function exportExcelCsv() {
    if (activeTab === 'lb1') {
      const csvContent = '\uFEFF' + buildLB1Csv(lb1Rows);
      const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
      const url = URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = `laporan_sp3_lb1_${startDate}_${endDate}.csv`;
      link.click();
      URL.revokeObjectURL(url);
      return;
    }

    if (activeTab === 'lb4') {
      const csvContent = '\uFEFF' + buildLB4Csv(lb4Summary);
      const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
      const url = URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = `laporan_sp3_lb4_${startDate}_${endDate}.csv`;
      link.click();
      URL.revokeObjectURL(url);
      return;
    }

    let headers = [];
    let rows = [];

    if (activeTab === 'kunjungan') {
      headers = ['Tanggal', 'ID Kunjungan', 'No Antrean', 'No RM', 'Nama Pasien', 'Poli', 'Dokter', 'Penjamin', 'Tipe', 'Status'];
      rows = visitsData.map(v => [
        formatDateTime(v.visit_date),
        v.visit_id,
        v.queue_number || '-',
        v.patients?.no_rm || '-',
        v.patients?.full_name || '-',
        v.clinics?.name || '-',
        v.employees?.full_name || '-',
        v.payors?.name || 'Umum',
        v.visit_type,
        v.status_periksa === '1' ? 'Selesai' : 'Menunggu'
      ]);
    } else if (activeTab === 'penyakit') {
      const totalCases = diagnosisRanking.reduce((s, d) => s + d.count, 0) || 1;
      headers = ['Peringkat', 'Kode ICD-10', 'Nama Diagnosis', 'Kategori', 'Jumlah Kasus', 'Persentase (%)'];
      rows = diagnosisRanking.map((d, idx) => [
        idx + 1,
        d.code,
        d.name,
        d.category,
        d.count,
        ((d.count / totalCases) * 100).toFixed(1)
      ]);
    } else if (activeTab === 'farmasi') {
      headers = ['No', 'Nama Obat', 'Kategori', 'Satuan', 'Frekuensi Resep', 'Total Jumlah Keluar', 'Total Nilai (Rp)'];
      rows = drugRanking.map((d, idx) => [
        idx + 1,
        d.name,
        d.category,
        d.unit,
        d.rxCount,
        d.totalQty,
        d.totalValue
      ]);
    } else if (activeTab === 'pendapatan') {
      headers = ['No', 'Nama Tindakan', 'Kategori', 'Jumlah Item', 'Total Nominal (Rp)'];
      rows = treatmentSummary.map((t, idx) => [
        idx + 1,
        t.name,
        t.category,
        t.totalQty,
        t.totalAmount
      ]);
    }

    const csvEscape = (val) => `"${String(val ?? '').replace(/"/g, '""')}"`;
    const csvContent = '\uFEFF' + [
      headers.map(csvEscape).join(','),
      ...rows.map(r => r.map(csvEscape).join(','))
    ].join('\r\n');

    const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `laporan_${activeTab}_${startDate}_${endDate}.csv`;
    link.click();
    URL.revokeObjectURL(url);
  }

  function exportSp3Pdf(type) {
    const facilityName = puskesmasInfo.name || 'UPTD Puskesmas';
    const periodLabel = `Periode: ${formatDate(startDate)} s/d ${formatDate(endDate)}`;

    if (type === 'lb1') {
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      doc.setFontSize(13);
      doc.text(`LAPORAN BULANAN DATA KESAKITAN (SP3 - LB1)`, 14, 14);
      doc.setFontSize(9);
      doc.text(`${facilityName} | ${periodLabel}`, 14, 20);

      autoTable(doc, {
        startY: 25,
        head: [['ICD-10', 'Nama Penyakit', ...LB1_AGE_GROUPS, 'L', 'P', 'Baru', 'Lama', 'Total']],
        body: lb1Rows.map((r) => [
          r.code,
          r.name,
          ...LB1_AGE_GROUPS.map((grp) => r.ageGroups?.[grp] ?? 0),
          r.L,
          r.P,
          r.baru,
          r.lama,
          r.total
        ]),
        styles: { fontSize: 6.5, cellPadding: 1.5 },
        headStyles: { fillColor: [5, 150, 105] }
      });

      doc.save(`SP3_LB1_Kesakitan_${startDate}_${endDate}.pdf`);
      return;
    }

    const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
    doc.setFontSize(13);
    doc.text(`LAPORAN BULANAN KEGIATAN PUSKESMAS (SP3 - LB4)`, 14, 16);
    doc.setFontSize(9);
    doc.text(`${facilityName} | ${periodLabel}`, 14, 22);

    autoTable(doc, {
      startY: 28,
      head: [['Kategori', 'Kegiatan Puskesmas', 'Jumlah']],
      body: (lb4Summary.items || []).map((item) => [item.kategori, item.kegiatan, item.jumlah]),
      styles: { fontSize: 9, cellPadding: 3 },
      headStyles: { fillColor: [5, 150, 105] },
      columnStyles: { 2: { halign: 'right' } }
    });

    doc.save(`SP3_LB4_Kegiatan_Puskesmas_${startDate}_${endDate}.pdf`);
  }

  onMount(async () => {
    try {
      const currentUser = await getCurrentUser();
      profile = currentUser?.profile || null;
    } catch (e) {
      console.error('Auth error:', e);
    }
    await loadReports();
  });

  onDestroy(() => {
    if (chartInstance) {
      chartInstance.destroy();
      chartInstance = null;
    }
  });
</script>

<svelte:head>
  <title>Laporan & Statistik - SMARTHEALTH</title>
</svelte:head>

<div class="space-y-6">
  <!-- Print Letterhead (Kop Puskesmas) -->
  <div class="hidden print:block border-b-2 border-gray-800 pb-3 mb-4">
    <div class="text-center">
      <p class="text-xs font-semibold uppercase tracking-wider text-gray-600">
        Pemerintah {puskesmasInfo.city || 'Kabupaten/Kota'} &mdash; Dinas Kesehatan
      </p>
      <h1 class="text-xl font-bold uppercase text-gray-900 mt-0.5">
        {puskesmasInfo.name || 'UPTD Puskesmas'}
      </h1>
      <p class="text-xs text-gray-700">
        {[puskesmasInfo.address, puskesmasInfo.district, puskesmasInfo.city, puskesmasInfo.province].filter(Boolean).join(', ') || 'Alamat Puskesmas'}
        {#if puskesmasInfo.phone} &bull; Telp: {puskesmasInfo.phone}{/if}
        {#if puskesmasInfo.email} &bull; Email: {puskesmasInfo.email}{/if}
      </p>
    </div>
    <div class="mt-3 pt-2 border-t border-gray-300 flex items-center justify-between text-xs text-gray-700">
      <div>
        <span class="font-semibold">Laporan:</span> {tabs.find(t => t.id === activeTab)?.label}
        &nbsp;|&nbsp;
        <span class="font-semibold">Periode:</span> {formatDate(startDate)} s/d {formatDate(endDate)}
      </div>
      <div>
        <span class="font-semibold">Dicetak:</span> {formatDateTime(new Date().toISOString())}
      </div>
    </div>
  </div>

  <!-- Page Header + Controls -->
  <div class="flex flex-col lg:flex-row lg:items-center lg:justify-between gap-4 print:hidden">
    <div>
      <h1 class="text-2xl font-bold text-gray-900">Laporan & Statistik</h1>
      <p class="text-sm text-gray-500 mt-1">
        Ringkasan pelayanan, 10 besar penyakit, pemakaian obat, dan tindakan pendapatan
        {#if puskesmasInfo.name} &mdash; <span class="font-medium text-emerald-700">{puskesmasInfo.name}</span>{/if}
      </p>
    </div>

    <div class="flex flex-wrap items-center gap-2">
      <div class="flex items-center gap-1.5 bg-white border border-gray-200 rounded-lg px-2.5 py-1.5">
        <span class="text-xs text-gray-500">Dari:</span>
        <input type="date" class="text-sm border-0 focus:outline-none focus:ring-0 p-0" bind:value={startDate} onchange={loadReports} />
      </div>
      <div class="flex items-center gap-1.5 bg-white border border-gray-200 rounded-lg px-2.5 py-1.5">
        <span class="text-xs text-gray-500">Sampai:</span>
        <input type="date" class="text-sm border-0 focus:outline-none focus:ring-0 p-0" bind:value={endDate} onchange={loadReports} />
      </div>
      <button type="button" class="btn-secondary btn-sm flex items-center gap-1.5" onclick={exportExcelCsv} disabled={loading}>
        <svg class="w-4 h-4 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5M16.5 12L12 16.5m0 0L7.5 12m4.5 4.5V3" />
        </svg>
        Ekspor Excel
      </button>
      <button type="button" class="btn-primary btn-sm flex items-center gap-1.5" onclick={() => window.print()}>
        <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M6.72 13.829c-.24.03-.48.062-.72.096m.72-.096a42.415 42.415 0 0110.56 0m-10.56 0L6.34 18m10.94-4.171c.24.03.48.062.72.096m-.72-.096L17.66 18m0 0l.229 2.523a1.125 1.125 0 01-1.12 1.227H7.231c-.662 0-1.18-.568-1.12-1.227L6.34 18m11.318 0h1.091A2.25 2.25 0 0021 15.75V9.456c0-1.081-.768-2.015-1.837-2.175a48.055 48.055 0 00-1.913-.247M6.34 18H5.25A2.25 2.25 0 013 15.75V9.456c0-1.081.768-2.015 1.837-2.175a48.041 48.041 0 011.913-.247m10.5 0a48.536 48.536 0 00-10.5 0m10.5 0V3.375c0-.621-.504-1.125-1.125-1.125h-8.25c-.621 0-1.125.504-1.125 1.125v3.659M18 10.5h.008v.008H18V10.5zm-3 0h.008v.008H15V10.5z" />
        </svg>
        Cetak PDF
      </button>
    </div>
  </div>

  <!-- 4 KPI Cards -->
  <div class="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4 print:grid-cols-4 print:gap-2">
    <div class="card p-5 border-l-4 border-emerald-500">
      <p class="text-xs font-medium uppercase tracking-wide text-gray-500">Total Kunjungan</p>
      <p class="text-2xl font-bold text-gray-900 mt-1">{kpi.totalVisits}</p>
      <p class="text-xs text-gray-500 mt-1">
        Rajal {kpi.rajalVisits} &bull; IGD {kpi.igdVisits} &bull; Ranap {kpi.ranapVisits}
      </p>
    </div>

    <div class="card p-5 border-l-4 border-sky-500">
      <p class="text-xs font-medium uppercase tracking-wide text-gray-500">Pasien Baru</p>
      <p class="text-2xl font-bold text-gray-900 mt-1">{kpi.newPatients}</p>
      <p class="text-xs text-gray-500 mt-1">Terdaftar pada periode filter</p>
    </div>

    <div class="card p-5 border-l-4 border-amber-500">
      <p class="text-xs font-medium uppercase tracking-wide text-gray-500">Total Resep Keluar</p>
      <p class="text-2xl font-bold text-gray-900 mt-1">{kpi.totalPrescriptions}</p>
      <p class="text-xs text-gray-500 mt-1">Diambil: {kpi.dispensedPrescriptions} resep</p>
    </div>

    <div class="card p-5 border-l-4 border-purple-500">
      <p class="text-xs font-medium uppercase tracking-wide text-gray-500">Total Pendapatan Umum</p>
      <p class="text-2xl font-bold text-purple-700 mt-1">{formatCurrency(kpi.generalRevenue)}</p>
      <p class="text-xs text-gray-500 mt-1">Total lunas semua penjamin: {formatCurrency(kpi.totalRevenue)}</p>
    </div>
  </div>

  <!-- Tabs + Content -->
  <div class="bg-white rounded-xl shadow-sm border border-gray-200 overflow-hidden print:border-0 print:shadow-none">
    <div class="flex overflow-x-auto border-b border-gray-200 print:hidden">
      {#each tabs as tab}
        <button
          type="button"
          class="px-5 py-3 text-sm font-medium whitespace-nowrap border-b-2 transition-colors
            {activeTab === tab.id
              ? 'border-emerald-600 text-emerald-700 bg-emerald-50/50'
              : 'border-transparent text-gray-500 hover:text-gray-700 hover:bg-gray-50'}"
          onclick={() => activeTab = tab.id}
        >
          {tab.label}
        </button>
      {/each}
    </div>

    <div class="p-6 space-y-6 print:p-0">
      {#if loading}
        <div class="flex items-center justify-center py-16">
          <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
        </div>
      {:else}
        <!-- Chart Section -->
        {#if activeTab !== 'lb1' && activeTab !== 'lb4'}
          <div class="border border-gray-100 rounded-xl p-4 bg-gray-50/60 print:break-inside-avoid">
            <h3 class="text-sm font-semibold text-gray-800 mb-3">
              {#if activeTab === 'kunjungan'}
                Tren Kunjungan Harian
              {:else if activeTab === 'penyakit'}
                Grafik 10 Besar Penyakit
              {:else if activeTab === 'farmasi'}
                Grafik 10 Besar Obat Keluar
              {:else}
                Grafik Nominal Tindakan per Kategori
              {/if}
            </h3>
            <div class="h-64">
              <canvas bind:this={chartCanvas}></canvas>
            </div>
          </div>
        {/if}

        <!-- Detailed Table per Tab -->
        {#if activeTab === 'kunjungan'}
          <div class="overflow-x-auto">
            <table class="w-full text-sm">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Tanggal</th>
                  <th class="table-header px-4 py-3 text-left">ID Kunjungan</th>
                  <th class="table-header px-4 py-3 text-left">Antrean</th>
                  <th class="table-header px-4 py-3 text-left">No. RM</th>
                  <th class="table-header px-4 py-3 text-left">Nama Pasien</th>
                  <th class="table-header px-4 py-3 text-left">Poliklinik</th>
                  <th class="table-header px-4 py-3 text-left">Dokter</th>
                  <th class="table-header px-4 py-3 text-left">Penjamin</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each visitsData as v}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell text-xs text-gray-500">{formatDateTime(v.visit_date)}</td>
                    <td class="table-cell font-mono text-xs">{v.visit_id}</td>
                    <td class="table-cell"><QueueBadge queueNumber={v.queue_number} size="sm" /></td>
                    <td class="table-cell font-mono text-xs text-emerald-700">{v.patients?.no_rm || '-'}</td>
                    <td class="table-cell font-medium">{v.patients?.full_name || '-'}</td>
                    <td class="table-cell">{v.clinics?.name || '-'}</td>
                    <td class="table-cell text-gray-600">{v.employees?.full_name || '-'}</td>
                    <td class="table-cell text-xs">{v.payors?.name || 'Umum'}</td>
                    <td class="table-cell">
                      <span class="badge {v.status_periksa === '1' ? 'badge-success' : 'badge-warning'}">
                        {v.status_periksa === '1' ? 'Selesai' : 'Menunggu'}
                      </span>
                    </td>
                  </tr>
                {:else}
                  <tr><td colspan="9" class="text-center py-8 text-gray-400">Tidak ada data kunjungan pada periode ini</td></tr>
                {/each}
              </tbody>
            </table>
          </div>
        {:else if activeTab === 'penyakit'}
          {@const totalCases = diagnosisRanking.reduce((s, d) => s + d.count, 0) || 1}
          <div class="overflow-x-auto">
            <table class="w-full text-sm">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-center w-16">Peringkat</th>
                  <th class="table-header px-4 py-3 text-left">Kode ICD-10</th>
                  <th class="table-header px-4 py-3 text-left">Nama Penyakit / Diagnosis</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-right">Jumlah Kasus</th>
                  <th class="table-header px-4 py-3 text-right">Persentase</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each diagnosisRanking as d, idx}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell text-center font-bold text-gray-700">#{idx + 1}</td>
                    <td class="table-cell font-mono font-semibold text-primary-700">{d.code}</td>
                    <td class="table-cell font-medium text-gray-900">{d.name}</td>
                    <td class="table-cell text-gray-500">{d.category}</td>
                    <td class="table-cell text-right font-semibold">{d.count}</td>
                    <td class="table-cell text-right text-gray-600">{((d.count / totalCases) * 100).toFixed(1)}%</td>
                  </tr>
                {:else}
                  <tr><td colspan="6" class="text-center py-8 text-gray-400">Belum ada data diagnosis pada periode ini</td></tr>
                {/each}
              </tbody>
            </table>
          </div>
        {:else if activeTab === 'farmasi'}
          <div class="overflow-x-auto">
            <table class="w-full text-sm">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-center w-14">No</th>
                  <th class="table-header px-4 py-3 text-left">Nama Obat</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Satuan</th>
                  <th class="table-header px-4 py-3 text-right">Frekuensi Resep</th>
                  <th class="table-header px-4 py-3 text-right">Total Qty Keluar</th>
                  <th class="table-header px-4 py-3 text-right">Total Nilai</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each drugRanking as drug, idx}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell text-center text-gray-500">{idx + 1}</td>
                    <td class="table-cell font-medium text-gray-900">{drug.name}</td>
                    <td class="table-cell text-gray-500">{drug.category}</td>
                    <td class="table-cell">{drug.unit}</td>
                    <td class="table-cell text-right">{drug.rxCount}</td>
                    <td class="table-cell text-right font-semibold text-blue-700">{drug.totalQty}</td>
                    <td class="table-cell text-right font-medium">{formatCurrency(drug.totalValue)}</td>
                  </tr>
                {:else}
                  <tr><td colspan="7" class="text-center py-8 text-gray-400">Belum ada pemakaian obat pada periode ini</td></tr>
                {/each}
              </tbody>
            </table>
          </div>
        {:else if activeTab === 'pendapatan'}
          <div class="space-y-6">
            <div>
              <h3 class="text-sm font-semibold text-gray-800 mb-3">Rekapitulasi Tindakan & Layanan</h3>
              <div class="overflow-x-auto">
                <table class="w-full text-sm">
                  <thead>
                    <tr>
                      <th class="table-header px-4 py-3 text-center w-14">No</th>
                      <th class="table-header px-4 py-3 text-left">Nama Tindakan / Tarif</th>
                      <th class="table-header px-4 py-3 text-left">Kategori</th>
                      <th class="table-header px-4 py-3 text-right">Jumlah</th>
                      <th class="table-header px-4 py-3 text-right">Total Nominal</th>
                    </tr>
                  </thead>
                  <tbody class="divide-y divide-gray-100">
                    {#each treatmentSummary as item, idx}
                      <tr class="hover:bg-gray-50">
                        <td class="table-cell text-center text-gray-500">{idx + 1}</td>
                        <td class="table-cell font-medium text-gray-900">{item.name}</td>
                        <td class="table-cell text-gray-500">{item.category}</td>
                        <td class="table-cell text-right">{item.totalQty}</td>
                        <td class="table-cell text-right font-semibold">{formatCurrency(item.totalAmount)}</td>
                      </tr>
                    {:else}
                      <tr><td colspan="5" class="text-center py-8 text-gray-400">Belum ada tagihan tindakan pada periode ini</td></tr>
                    {/each}
                  </tbody>
                </table>
              </div>
            </div>

            <div>
              <h3 class="text-sm font-semibold text-gray-800 mb-3">Daftar Tagihan / Invoice Kasir</h3>
              <div class="overflow-x-auto">
                <table class="w-full text-sm">
                  <thead>
                    <tr>
                      <th class="table-header px-4 py-3 text-left">ID Invoice</th>
                      <th class="table-header px-4 py-3 text-left">ID Kunjungan</th>
                      <th class="table-header px-4 py-3 text-left">Pasien</th>
                      <th class="table-header px-4 py-3 text-left">Penjamin</th>
                      <th class="table-header px-4 py-3 text-left">Status</th>
                      <th class="table-header px-4 py-3 text-right">Total Net</th>
                    </tr>
                  </thead>
                  <tbody class="divide-y divide-gray-100">
                    {#each invoicesData as inv}
                      <tr class="hover:bg-gray-50">
                        <td class="table-cell font-mono text-xs">{inv.invoice_id}</td>
                        <td class="table-cell font-mono text-xs">{inv.visit_id}</td>
                        <td class="table-cell font-medium">{inv.patient_visitations?.patients?.full_name || '-'}</td>
                        <td class="table-cell text-xs">{inv.patient_visitations?.payors?.name || 'Umum'}</td>
                        <td class="table-cell">
                          <span class="badge {inv.status === 'paid' ? 'badge-success' : 'badge-warning'}">
                            {inv.status === 'paid' ? 'Lunas' : 'Belum Lunas'}
                          </span>
                        </td>
                        <td class="table-cell text-right font-semibold">{formatCurrency(inv.net_amount)}</td>
                      </tr>
                    {:else}
                      <tr><td colspan="6" class="text-center py-8 text-gray-400">Belum ada invoice pada periode ini</td></tr>
                    {/each}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        {:else if activeTab === 'lb1'}
          <div class="space-y-4">
            <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2 print:hidden">
              <div>
                <h3 class="text-sm font-semibold text-gray-900">Laporan Bulanan Data Kesakitan (SP3 - LB1)</h3>
                <p class="text-xs text-gray-500">Rekapitulasi diagnosis ICD-10 berdasarkan 12 kelompok umur Kemenkes, jenis kelamin, dan jenis kasus</p>
              </div>
              <div class="flex items-center gap-2">
                <button type="button" class="btn-secondary btn-sm" onclick={exportExcelCsv}>
                  Ekspor CSV
                </button>
                <button type="button" class="btn-primary btn-sm" onclick={() => exportSp3Pdf('lb1')}>
                  Cetak PDF
                </button>
              </div>
            </div>

            <div class="overflow-x-auto">
              <table class="w-full text-xs">
                <thead>
                  <tr>
                    <th class="table-header px-2.5 py-2.5 text-left">ICD-10</th>
                    <th class="table-header px-2.5 py-2.5 text-left min-w-[180px]">Nama Penyakit</th>
                    {#each LB1_AGE_GROUPS as grp}
                      <th class="table-header px-2 py-2.5 text-right whitespace-nowrap">{grp}</th>
                    {/each}
                    <th class="table-header px-2 py-2.5 text-right">L</th>
                    <th class="table-header px-2 py-2.5 text-right">P</th>
                    <th class="table-header px-2 py-2.5 text-right">Baru</th>
                    <th class="table-header px-2 py-2.5 text-right">Lama</th>
                    <th class="table-header px-2.5 py-2.5 text-right">Total</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  {#each lb1Rows as row}
                    <tr class="hover:bg-gray-50">
                      <td class="table-cell px-2.5 py-2 font-mono font-semibold text-emerald-700">{row.code}</td>
                      <td class="table-cell px-2.5 py-2 font-medium text-gray-900">{row.name}</td>
                      {#each LB1_AGE_GROUPS as grp}
                        <td class="table-cell px-2 py-2 text-right text-gray-600">{row.ageGroups[grp] || 0}</td>
                      {/each}
                      <td class="table-cell px-2 py-2 text-right">{row.L}</td>
                      <td class="table-cell px-2 py-2 text-right">{row.P}</td>
                      <td class="table-cell px-2 py-2 text-right">{row.baru}</td>
                      <td class="table-cell px-2 py-2 text-right">{row.lama}</td>
                      <td class="table-cell px-2.5 py-2 text-right font-bold text-gray-900">{row.total}</td>
                    </tr>
                  {:else}
                    <tr>
                      <td colspan="19" class="text-center py-8 text-gray-400">Belum ada data kesakitan (LB1) pada periode ini</td>
                    </tr>
                  {/each}
                </tbody>
              </table>
            </div>
          </div>
        {:else if activeTab === 'lb4'}
          <div class="space-y-4">
            <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2 print:hidden">
              <div>
                <h3 class="text-sm font-semibold text-gray-900">Laporan Bulanan Kegiatan Puskesmas (SP3 - LB4)</h3>
                <p class="text-xs text-gray-500">Ringkasan kegiatan pelayanan Rawat Jalan, IGD, Rawat Inap, Laboratorium, Radiologi, dan Rujukan</p>
              </div>
              <div class="flex items-center gap-2">
                <button type="button" class="btn-secondary btn-sm" onclick={exportExcelCsv}>
                  Ekspor CSV
                </button>
                <button type="button" class="btn-primary btn-sm" onclick={() => exportSp3Pdf('lb4')}>
                  Cetak PDF
                </button>
              </div>
            </div>

            <div class="overflow-x-auto">
              <table class="w-full text-sm">
                <thead>
                  <tr>
                    <th class="table-header px-4 py-3 text-left">Kategori</th>
                    <th class="table-header px-4 py-3 text-left">Kegiatan Puskesmas</th>
                    <th class="table-header px-4 py-3 text-right w-32">Jumlah</th>
                  </tr>
                </thead>
                <tbody class="divide-y divide-gray-100">
                  {#each lb4Summary.items as item}
                    <tr class="hover:bg-gray-50">
                      <td class="table-cell text-gray-500">{item.kategori}</td>
                      <td class="table-cell font-medium text-gray-900">{item.kegiatan}</td>
                      <td class="table-cell text-right font-semibold text-emerald-700">{item.jumlah}</td>
                    </tr>
                  {:else}
                    <tr>
                      <td colspan="3" class="text-center py-8 text-gray-400">Belum ada data kegiatan Puskesmas (LB4) pada periode ini</td>
                    </tr>
                  {/each}
                </tbody>
              </table>
            </div>
          </div>
        {/if}
      {/if}
    </div>
  </div>

  <!-- Print Signature Block -->
  <div class="hidden print:grid grid-cols-2 gap-12 mt-12 pt-4 text-sm text-gray-900 break-inside-avoid">
    <div class="text-center">
      <p>Mengetahui,</p>
      <p class="font-semibold">Kepala {puskesmasInfo.name || 'Puskesmas'}</p>
      <div class="h-20"></div>
      <p class="font-bold underline">{puskesmasInfo.head_of_puskesmas || '........................................'}</p>
    </div>
    <div class="text-center">
      <p>{puskesmasInfo.city || 'Tempat'}, {formatDate(today)}</p>
      <p class="font-semibold">Petugas Pelapor</p>
      <div class="h-20"></div>
      <p class="font-bold underline">{profile?.full_name || '........................................'}</p>
    </div>
  </div>
</div>

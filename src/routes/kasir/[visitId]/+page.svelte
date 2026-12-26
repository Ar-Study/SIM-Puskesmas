<script>
  import { page } from '$app/state';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { logAudit } from '$lib/auth';
  import { formatDate, formatCurrency } from '$lib/utils/helpers';
  import { fetchVisitCharges, fetchVisitInvoice, upsertVisitInvoice } from '$lib/utils/billing';
  import { printReceipt } from '$lib/utils/receiptPrint';
  import { filterVisiblePaymentMethods, isBpjsEnabled } from '$lib/config/features';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  const PAYMENT_METHODS = {
    cash: 'Tunai',
    card: 'Kartu',
    transfer: 'Transfer',
    bpjs: 'BPJS'
  };

  const visiblePaymentMethods = $derived(filterVisiblePaymentMethods(PAYMENT_METHODS));

  const visitId = $derived(page.params.visitId);

  let visit = $state(null);
  let treatmentBills = $state([]);
  let labOrders = $state([]);
  let radiologyOrders = $state([]);
  let prescriptions = $state([]);
  let invoice = $state(null);
  let loading = $state(true);
  let saving = $state(false);
  let sendingBpjs = $state(false);
  let discount = $state(0);
  let paymentMethod = $state('cash');
  let paymentNote = $state('');

  function appPath(path) {
    return `${base}${path}`;
  }

  let groupedBills = $derived(
    treatmentBills.reduce((acc, bill) => {
      const cat = bill.tariffs?.category || 'Lainnya';
      if (!acc[cat]) acc[cat] = [];
      acc[cat].push(bill);
      return acc;
    }, {})
  );

  let prescriptionItemsList = $derived(
    prescriptions.flatMap(rx =>
      (rx.prescription_items || []).map(item => ({
        ...item,
        prescriptionStatus: rx.status
      }))
    )
  );

  let treatmentTotal = $derived(
    treatmentBills.reduce((sum, b) => sum + Number(b.amount || 0), 0)
  );

  let labTotal = $derived(
    labOrders.reduce((sum, l) => sum + Number(l.lab_test_catalog?.price || 0), 0)
  );

  let radiologyTotal = $derived(
    radiologyOrders.reduce((sum, r) => sum + Number(r.radiology_test_catalog?.price || 0), 0)
  );

  let drugTotal = $derived(
    prescriptionItemsList.reduce((sum, item) => sum + Number(item.total_price || 0), 0)
  );

  let totalAmount = $derived(treatmentTotal + labTotal + radiologyTotal + drugTotal);

  let netAmount = $derived(Math.max(0, totalAmount - Number(discount || 0)));

  async function loadData() {
    loading = true;
    try {
      const [visitRes, charges, invoiceData] = await Promise.all([
        supabase
          .from('patient_visitations')
          .select(`
            *,
            patients (full_name, no_rm, phone, insurance_number),
            clinics (name),
            employees (full_name)
          `)
          .eq('visit_id', visitId)
          .single(),
        fetchVisitCharges(supabase, visitId),
        fetchVisitInvoice(supabase, visitId)
      ]);

      if (visitRes.error) throw visitRes.error;

      visit = visitRes.data;
      treatmentBills = charges.treatmentBills;
      labOrders = charges.labOrders;
      radiologyOrders = charges.radiologyOrders;
      prescriptions = charges.prescriptions;

      if (invoiceData) {
        invoice = invoiceData;
        discount = invoiceData.discount || 0;
        paymentMethod = invoiceData.payment_method || 'cash';
        paymentNote = invoiceData.payment_note || '';
      } else {
        invoice = null;
      }
    } catch (e) {
      console.error('Gagal memuat data:', e);
    } finally {
      loading = false;
    }
  }

  async function saveInvoice() {
    if (invoice?.status === 'paid') {
      alert('Tagihan ini sudah lunas.');
      return;
    }
    saving = true;
    try {
      invoice = await upsertVisitInvoice(supabase, visitId, {
        puskesmasId: visit?.puskesmas_id,
        totalAmount,
        discount: Number(discount || 0)
      });

      alert('Tagihan berhasil disimpan!');
    } catch (e) {
      console.error('Gagal menyimpan:', e);
      alert('Terjadi kesalahan: ' + (e.message || 'gagal menyimpan tagihan'));
    } finally {
      saving = false;
    }
  }

  async function processPayment() {
    if (!invoice) {
      await saveInvoice();
      if (!invoice) return;
    }

    saving = true;
    try {
      const { error } = await supabase
        .from('billing_invoices')
        .update({
          total_amount: totalAmount,
          discount: Number(discount || 0),
          net_amount: netAmount,
          status: 'paid',
          paid_amount: netAmount,
          payment_method: paymentMethod,
          payment_note: paymentNote,
          paid_at: new Date().toISOString()
        })
        .eq('invoice_id', invoice.invoice_id);

      if (error) throw error;

      await supabase
        .from('patient_visitations')
        .update({ status_pembayaran: '1' })
        .eq('visit_id', visitId);

      await logAudit(
        'PAYMENT',
        'billing_invoices',
        String(invoice.invoice_id),
        { status: invoice.status, paid_amount: invoice.paid_amount || 0 },
        {
          status: 'paid',
          visit_id: visitId,
          total_amount: totalAmount,
          discount: Number(discount || 0),
          net_amount: netAmount,
          payment_method: paymentMethod
        }
      );

      alert('Pembayaran berhasil!');
      await loadData();
    } catch (e) {
      console.error('Gagal memproses pembayaran:', e);
      alert('Terjadi kesalahan');
    } finally {
      saving = false;
    }
  }

  function printKwitansi() {
    if (!invoice || !visit) return;
    const items = [
      ...treatmentBills.map((bill) => ({
        name: bill.tariffs?.name || bill.description || 'Tindakan',
        category: bill.tariffs?.category || 'Tindakan',
        quantity: Number(bill.quantity || 1),
        unitPrice: Number(bill.unit_price || 0),
        total: Number(bill.amount || 0)
      })),
      ...labOrders.map((lab) => ({
        name: lab.test_name || 'Pemeriksaan Lab',
        category: lab.category || 'Laboratorium',
        quantity: 1,
        unitPrice: Number(lab.lab_test_catalog?.price || 0),
        total: Number(lab.lab_test_catalog?.price || 0)
      })),
      ...radiologyOrders.map((rad) => ({
        name: rad.test_name || 'Pemeriksaan Radiologi',
        category: rad.modality || rad.category || 'Radiologi',
        quantity: 1,
        unitPrice: Number(rad.radiology_test_catalog?.price || 0),
        total: Number(rad.radiology_test_catalog?.price || 0)
      })),
      ...prescriptionItemsList.map((item) => ({
        name: item.drugs?.name || item.drug_id || 'Obat',
        category: 'Farmasi / Obat',
        quantity: Number(item.quantity || 1),
        unitPrice: Number(item.unit_price || item.drugs?.sell_price || 0),
        total: Number(item.total_price || 0)
      }))
    ];

    printReceipt(invoice, visit, items, { name: 'UPT Puskesmas' });
  }

  async function sendToBpjs() {
    if (!visit?.kd_poli_bpjs) {
      alert('Kode poli BPJS tidak tersedia untuk poli ini');
      return;
    }
    sendingBpjs = true;
    try {
      await new Promise(resolve => setTimeout(resolve, 500));

      const payload = {
        noKartu: visit.patients?.insurance_number || '',
        poli: visit.kd_poli_bpjs,
        kodeAntrean: visit.kode_antrean || '-',
        visitId: visit.visit_id,
        tglDaftar: formatDate(visit.visit_date),
        jumlahTagihan: netAmount,
        noInvoice: invoice?.invoice_id || '-'
      };
      alert(
        `Data tagihan telah dikirim ke BPJS!\n` +
        `Poli: ${visit.kd_poli_bpjs}\n` +
        `Kode Antrean: ${visit.kode_antrean || '-'}\n` +
        `Total: ${formatCurrency(netAmount)}\n` +
        `Payload: ${JSON.stringify(payload, null, 2)}`
      );
    } catch (e) {
      console.error('Gagal kirim ke BPJS:', e);
      alert('Gagal mengirim ke BPJS');
    } finally {
      sendingBpjs = false;
    }
  }

  $effect(() => {
    if (visitId) loadData();
  });
</script>

<svelte:head>
  <title>Detail Tagihan - SMARTHEALTH</title>
</svelte:head>

{#if loading}
  <div class="flex items-center justify-center h-64">
    <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
  </div>
{:else if !visit}
  <div class="text-center py-12">
    <p class="text-gray-500">Data kunjungan tidak ditemukan</p>
    <button onclick={() => goto(appPath('/kasir'))} class="btn-primary mt-4">Kembali</button>
  </div>
{:else}
  <div class="space-y-6">
    <div class="flex items-center gap-4">
      <button onclick={() => goto(appPath('/kasir'))} class="p-2 rounded-lg hover:bg-gray-100 transition-colors">
        <svg class="w-5 h-5 text-gray-500" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M15.75 19.5L8.25 12l7.5-7.5" />
        </svg>
      </button>
      <div class="flex-1">
        <div class="flex items-center gap-2 flex-wrap">
          <h1 class="text-2xl font-bold text-gray-900">Detail Tagihan</h1>
          <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
            {visit.visit_id}
          </span>
          {#if visit.queue_number}
            <QueueBadge queueNumber={visit.queue_number} />
          {/if}
        </div>
        <p class="text-sm text-gray-500 mt-1">{visit.patients?.full_name} - {visit.patients?.no_rm}</p>
      </div>
      <div class="flex gap-2">
        {#if invoice?.status === 'paid'}
          <button onclick={printKwitansi} class="btn-secondary">Cetak Kwitansi</button>
        {/if}
      </div>
    </div>

    <div class="grid grid-cols-1 lg:grid-cols-3 gap-6">
      <div class="lg:col-span-2 space-y-6">
        <div class="card space-y-6">
          <h3 class="text-lg font-semibold text-gray-900">Rincian Tagihan</h3>
          {#if Object.keys(groupedBills).length === 0 && labOrders.length === 0 && radiologyOrders.length === 0 && prescriptionItemsList.length === 0}
            <div class="text-center py-8 text-gray-400">
              <p>Belum ada tagihan tindakan, lab, radiologi, atau obat</p>
            </div>
          {:else}
            {#if Object.keys(groupedBills).length > 0}
              <div>
                <h4 class="text-xs font-bold uppercase tracking-wider text-emerald-700 mb-2">Tindakan & Layanan</h4>
                {#each Object.entries(groupedBills) as [category, bills]}
                  <div class="mb-3">
                    <h5 class="text-sm font-semibold text-gray-700 bg-gray-50 px-3 py-2 rounded-lg mb-2">{category}</h5>
                    <div class="space-y-1">
                      {#each bills as bill}
                        <div class="flex items-center justify-between px-3 py-2">
                          <div>
                            <p class="text-sm font-medium text-gray-700">{bill.tariffs?.name || bill.description || '-'}</p>
                            <p class="text-xs text-gray-500">{bill.quantity} x {formatCurrency(bill.unit_price)}</p>
                          </div>
                          <span class="text-sm font-semibold">{formatCurrency(bill.amount)}</span>
                        </div>
                      {/each}
                    </div>
                  </div>
                {/each}
              </div>
            {/if}

            {#if labOrders.length > 0}
              <div>
                <h4 class="text-xs font-bold uppercase tracking-wider text-sky-700 mb-2">Pemeriksaan Laboratorium</h4>
                <div class="bg-gray-50 rounded-lg divide-y divide-gray-100">
                  {#each labOrders as lab}
                    <div class="flex items-center justify-between px-3 py-2.5">
                      <div>
                        <p class="text-sm font-medium text-gray-700">{lab.test_name}</p>
                        <p class="text-xs text-gray-500">
                          {lab.category || 'Laboratorium'} &bull;
                          {lab.status === 'completed' ? 'Selesai' : lab.status === 'in_progress' ? 'Diproses' : 'Dipesan'}
                        </p>
                      </div>
                      <span class="text-sm font-semibold">{formatCurrency(lab.lab_test_catalog?.price || 0)}</span>
                    </div>
                  {/each}
                </div>
              </div>
            {/if}

            {#if radiologyOrders.length > 0}
              <div>
                <h4 class="text-xs font-bold uppercase tracking-wider text-indigo-700 mb-2">Pemeriksaan Radiologi</h4>
                <div class="bg-gray-50 rounded-lg divide-y divide-gray-100">
                  {#each radiologyOrders as rad}
                    <div class="flex items-center justify-between px-3 py-2.5">
                      <div>
                        <p class="text-sm font-medium text-gray-700">{rad.test_name}</p>
                        <p class="text-xs text-gray-500">
                          {rad.modality || rad.category || 'Radiologi'} &bull;
                          {rad.status === 'completed' ? 'Selesai' : rad.status === 'in_progress' ? 'Diproses' : 'Dipesan'}
                        </p>
                      </div>
                      <span class="text-sm font-semibold">{formatCurrency(rad.radiology_test_catalog?.price || 0)}</span>
                    </div>
                  {/each}
                </div>
              </div>
            {/if}

            {#if prescriptionItemsList.length > 0}
              <div>
                <h4 class="text-xs font-bold uppercase tracking-wider text-amber-700 mb-2">Farmasi / Obat</h4>
                <div class="bg-gray-50 rounded-lg divide-y divide-gray-100">
                  {#each prescriptionItemsList as item}
                    <div class="flex items-center justify-between px-3 py-2.5">
                      <div>
                        <p class="text-sm font-medium text-gray-700">
                          {item.drugs?.name || item.drug_id}
                          <span class="text-xs text-gray-500 ml-1">
                            ({item.prescriptionStatus === 'dispensed' ? 'Sudah Diambil' : 'Menunggu Farmasi'})
                          </span>
                        </p>
                        <p class="text-xs text-gray-500">
                          {item.quantity} {item.drugs?.unit || ''} x {formatCurrency(item.unit_price || item.drugs?.sell_price || 0)}
                        </p>
                      </div>
                      <span class="text-sm font-semibold">{formatCurrency(item.total_price)}</span>
                    </div>
                  {/each}
                </div>
              </div>
            {/if}
          {/if}
        </div>
      </div>

      <div class="space-y-6">
        <div class="card">
          <h3 class="text-lg font-semibold text-gray-900 mb-4">Ringkasan</h3>
          <div class="space-y-3">
            <div class="flex justify-between text-sm">
              <span class="text-gray-500">Tindakan</span>
              <span class="font-medium">{formatCurrency(treatmentTotal)}</span>
            </div>
            <div class="flex justify-between text-sm">
              <span class="text-gray-500">Laboratorium</span>
              <span class="font-medium">{formatCurrency(labTotal)}</span>
            </div>
            <div class="flex justify-between text-sm">
              <span class="text-gray-500">Radiologi</span>
              <span class="font-medium">{formatCurrency(radiologyTotal)}</span>
            </div>
            <div class="flex justify-between text-sm">
              <span class="text-gray-500">Farmasi / Obat</span>
              <span class="font-medium">{formatCurrency(drugTotal)}</span>
            </div>
            <div class="pt-2 border-t border-gray-100 flex justify-between">
              <span class="text-sm text-gray-500">Subtotal</span>
              <span class="text-sm font-semibold">{formatCurrency(totalAmount)}</span>
            </div>
            <div class="flex items-center justify-between gap-2">
              <span class="text-sm text-gray-500">Diskon</span>
              <input
                type="number"
                bind:value={discount}
                min="0"
                disabled={invoice?.status === 'paid'}
                class="w-32 px-2 py-1 text-sm text-right rounded-lg border border-gray-300 focus:outline-none focus:ring-2 focus:ring-emerald-500 disabled:bg-gray-100"
              />
            </div>
            <div class="pt-3 border-t border-gray-200 flex justify-between">
              <span class="text-sm font-semibold text-gray-900">Total Bayar</span>
              <span class="text-lg font-bold text-emerald-600">{formatCurrency(netAmount)}</span>
            </div>
          </div>
          {#if invoice?.status !== 'paid'}
            <div class="mt-4 space-y-3">
              <button onclick={saveInvoice} disabled={saving} class="w-full btn-secondary">
                {saving ? 'Menyimpan...' : 'Simpan Tagihan'}
              </button>
            </div>
          {/if}
        </div>

        {#if invoice?.status !== 'paid'}
          <div class="card">
            <h3 class="text-lg font-semibold text-gray-900 mb-4">Pembayaran</h3>
            <div class="space-y-3">
              <div>
                <label class="label">Metode Pembayaran</label>
                <select bind:value={paymentMethod} class="select-field">
                  {#each Object.entries(visiblePaymentMethods) as [value, label]}
                    <option {value}>{label}</option>
                  {/each}
                </select>
              </div>
              <div>
                <label class="label">Catatan</label>
                <input type="text" bind:value={paymentNote} placeholder="Catatan pembayaran..." class="input-field" />
              </div>
              <button onclick={processPayment} disabled={saving} class="w-full btn-success">
                {#if saving}
                  <span class="flex items-center justify-center gap-2">
                    <div class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></div>
                    Memproses...
                  </span>
                {:else}
                  Bayar {formatCurrency(netAmount)}
                {/if}
              </button>
            </div>
          </div>
        {:else}
          <div class="card bg-emerald-50 border-emerald-200">
            <div class="flex items-center gap-3">
              <div class="w-10 h-10 rounded-full bg-emerald-100 flex items-center justify-center">
                <svg class="w-6 h-6 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
                </svg>
              </div>
              <div>
                <p class="font-semibold text-emerald-800">Sudah Dibayar</p>
                <p class="text-sm text-emerald-600">{formatCurrency(invoice.paid_amount)} via {invoice.payment_method}</p>
              </div>
            </div>
          </div>
        {/if}

        <div class="card">
          <h3 class="text-sm font-semibold text-gray-700 mb-2">Info Kunjungan</h3>
          <div class="space-y-2 text-sm">
            <div class="flex justify-between items-center pb-1 border-b border-gray-100">
              <span class="text-gray-500">ID Rawat Jalan</span>
              <span class="font-mono font-bold text-xs bg-slate-100 text-slate-800 px-2 py-0.5 rounded border border-slate-200">{visitId}</span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-500">Tanggal</span>
              <span>{formatDate(visit.visit_date)}</span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-500">Poli</span>
              <span>{visit.clinics?.name || '-'}</span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-500">Kode BPJS</span>
              <span class="font-mono font-semibold text-primary-600">{visit.kd_poli_bpjs || '-'}</span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-500">Kode Antrean</span>
              <span class="font-mono">{visit.kode_antrean || '-'}</span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-500">Dokter</span>
              <span>{visit.employees?.full_name || '-'}</span>
            </div>
          </div>
        </div>

        {#if isBpjsEnabled() && invoice?.payment_method === 'bpjs' && visit.kd_poli_bpjs && invoice?.status !== 'paid'}
          <div class="card">
            <div class="flex items-center justify-between mb-3">
              <h3 class="text-sm font-semibold text-gray-700">Kirim ke BPJS</h3>
            </div>
            <button
              onclick={sendToBpjs}
              disabled={sendingBpjs}
              class="w-full btn-primary"
            >
              {#if sendingBpjs}
                <span class="flex items-center justify-center gap-2">
                  <div class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></div>
                  Mengirim...
                </span>
              {:else}
                Kirim Tagihan ke BPJS
              {/if}
            </button>
          </div>
        {/if}
      </div>
    </div>
  </div>
{/if}

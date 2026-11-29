<script>
  import { page } from '$app/state';
  import { goto } from '$app/navigation';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import { formatDate, formatDateTime, formatCurrency, calculateAge } from '$lib/utils/helpers';
  import { DISCHARGE_CONDITIONS, VISIT_TYPES } from '$lib/utils/constants';
  import QueueBadge from '$lib/components/QueueBadge.svelte';

  const patientId = $derived(page.params.patientId);

  let patient = $state(null);
  let visits = $state([]);
  let loading = $state(true);
  let expandedVisit = $state(null);

  function appPath(path) {
    return `${base}${path}`;
  }

  async function loadData() {
    loading = true;
    try {
      const [patientRes, visitsRes] = await Promise.all([
        supabase.from('patients').select('*, payors(name)').eq('patient_id', patientId).single(),
        supabase
          .from('patient_visitations')
          .select(`
            *,
            clinics (name),
            employees (full_name),
            payors (name),
            assessments (*),
            cppt (*),
            patient_diagnoses (
              *,
              diagnoses (code, name, category)
            ),
            lab_orders (
              *,
              lab_analysis (*)
            ),
            radiology_orders (*),
            prescriptions (
              *,
              employees (full_name),
              prescription_items (
                *,
                drugs (name, generic_name, unit)
              )
            ),
            treatment_bills (
              *,
              tariffs (name, category)
            ),
            billing_invoices (*),
            inpatient_admissions (
              *,
              inpatient_beds (bed_number, inpatient_rooms (name, class)),
              employees (full_name),
              nursing_care_plans (*),
              vital_sign_observations (*)
            )
          `)
          .eq('patient_id', patientId)
          .order('visit_date', { ascending: false })
      ]);

      if (patientRes.error) throw patientRes.error;
      if (visitsRes.error) throw visitsRes.error;

      patient = patientRes.data;
      visits = visitsRes.data || [];
      if (visits.length > 0 && !expandedVisit) {
        expandedVisit = visits[0].visit_id;
      }
    } catch (e) {
      console.error('Gagal memuat data rekam medis:', e);
    } finally {
      loading = false;
    }
  }

  function toggleVisit(visitId) {
    expandedVisit = expandedVisit === visitId ? null : visitId;
  }

  $effect(() => {
    if (patientId) loadData();
  });
</script>

<svelte:head>
  <title>Rekam Medis - {patient?.full_name || 'Pasien'} - SMARTHEALTH</title>
</svelte:head>

{#if loading}
  <div class="flex items-center justify-center h-64">
    <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
  </div>
{:else if !patient}
  <div class="text-center py-12">
    <p class="text-gray-500">Data pasien tidak ditemukan</p>
    <button onclick={() => goto(appPath('/rekam-medis'))} class="btn-primary mt-4">Kembali</button>
  </div>
{:else}
  <div class="space-y-6">
    <div class="flex items-center gap-4">
      <button onclick={() => goto(appPath('/rekam-medis'))} class="p-2 rounded-lg hover:bg-gray-100 transition-colors" aria-label="Kembali">
        <svg class="w-5 h-5 text-gray-500" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M15.75 19.5L8.25 12l7.5-7.5" />
        </svg>
      </button>
      <div>
        <h1 class="text-2xl font-bold text-gray-900">Rekam Medis Pasien</h1>
        <p class="text-sm text-gray-500 mt-1">Riwayat lengkap kunjungan, asesmen, CPPT, diagnosa, lab, obat, tindakan, dan rawat inap</p>
      </div>
    </div>

    <div class="card">
      <div class="flex items-start gap-4">
        <div class="w-16 h-16 rounded-full bg-emerald-100 text-emerald-700 flex items-center justify-center text-xl font-bold flex-shrink-0">
          {patient.full_name?.charAt(0) || '?'}
        </div>
        <div class="flex-1">
          <div class="flex flex-wrap items-center gap-3 mb-2">
            <h2 class="text-xl font-bold text-gray-900">{patient.full_name}</h2>
            <span class="badge badge-info">{patient.gender === 'L' ? 'Laki-laki' : 'Perempuan'}</span>
            {#if patient.payors?.name}
              <span class="badge badge-success">{patient.payors.name}</span>
            {/if}
          </div>
          <div class="grid grid-cols-2 sm:grid-cols-4 gap-4 mt-3">
            <div>
              <p class="text-xs text-gray-500">No RM</p>
              <p class="text-sm font-semibold font-mono text-gray-900">{patient.no_rm}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">NIK</p>
              <p class="text-sm font-semibold font-mono text-gray-900">{patient.nik || '-'}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Tanggal Lahir / Umur</p>
              <p class="text-sm font-semibold text-gray-900">{formatDate(patient.date_of_birth)} ({calculateAge(patient.date_of_birth)})</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Telepon</p>
              <p class="text-sm font-semibold text-gray-900">{patient.phone || '-'}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Golongan Darah</p>
              <p class="text-sm font-semibold text-gray-900">{patient.blood_type || '-'}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Agama / Perkawinan</p>
              <p class="text-sm font-semibold text-gray-900">{patient.religion || '-'} / {patient.marital_status || '-'}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Pekerjaan / No. Asuransi</p>
              <p class="text-sm font-semibold text-gray-900">{patient.occupation || '-'} / {patient.insurance_number || '-'}</p>
            </div>
            <div>
              <p class="text-xs text-gray-500">Kontak Darurat</p>
              <p class="text-sm font-semibold text-gray-900">{patient.emergency_contact_name || '-'} {patient.emergency_contact_phone ? `(${patient.emergency_contact_phone})` : ''}</p>
            </div>
          </div>
          {#if patient.address}
            <div class="mt-3">
              <p class="text-xs text-gray-500">Alamat</p>
              <p class="text-sm text-gray-700">{patient.address}{patient.rt ? ` RT ${patient.rt}` : ''}{patient.rw ? `/RW ${patient.rw}` : ''}{patient.village ? `, ${patient.village}` : ''}{patient.district ? `, ${patient.district}` : ''}{patient.city ? `, ${patient.city}` : ''}{patient.province ? ` - ${patient.province}` : ''}</p>
            </div>
          {/if}
        </div>
      </div>
    </div>

    <div class="card">
      <h3 class="text-lg font-semibold text-gray-900 mb-4">Riwayat Kunjungan &amp; Rekam Medis ({visits.length})</h3>
      {#if visits.length === 0}
        <div class="text-center py-8 text-gray-400">
          <p>Belum ada riwayat kunjungan</p>
        </div>
      {:else}
        <div class="space-y-4">
          {#each visits as visit}
            {@const latestAssessment = visit.assessments?.slice().sort((a, b) => new Date(b.created_at) - new Date(a.created_at))[0]}
            {@const invoice = visit.billing_invoices?.[0]}
            {@const totalBills = (visit.treatment_bills || []).reduce((s, b) => s + (b.amount || 0), 0)}
            {@const admission = visit.inpatient_admissions?.[0]}
            <div class="border border-gray-200 rounded-xl overflow-hidden">
              <button
                onclick={() => toggleVisit(visit.visit_id)}
                class="w-full flex flex-wrap items-center justify-between gap-3 p-4 hover:bg-gray-50 transition-colors text-left"
              >
                <div class="flex items-center gap-3 flex-wrap">
                  <span class="font-mono text-xs font-semibold px-2 py-0.5 rounded bg-slate-100 text-slate-800 border border-slate-200">
                    {visit.visit_id}
                  </span>
                  {#if visit.queue_number}
                    <QueueBadge queueNumber={visit.queue_number} />
                  {/if}
                  <div>
                    <p class="text-sm font-semibold text-gray-900">{formatDateTime(visit.visit_date)}</p>
                    <p class="text-xs text-gray-500">
                      {visit.clinics?.name || '-'} &bull; {VISIT_TYPES[visit.visit_type] || visit.visit_type} &bull; Dokter: {visit.employees?.full_name || '-'}
                    </p>
                  </div>
                </div>
                <div class="flex items-center gap-2 flex-wrap">
                  {#if admission}
                    <span class="badge {admission.status === 'admitted' ? 'bg-purple-100 text-purple-800' : 'badge-info'}">
                      {admission.status === 'admitted' ? 'Dirawat Inap' : `Pulang (${DISCHARGE_CONDITIONS[admission.discharge_condition] || 'Selesai'})`}
                    </span>
                  {/if}
                  {#if visit.status_periksa === '1'}
                    <span class="badge badge-success">Selesai Periksa</span>
                  {:else}
                    <span class="badge badge-warning">Menunggu</span>
                  {/if}
                  {#if invoice}
                    <span class="badge {invoice.status === 'paid' ? 'badge-success' : 'badge-warning'}">
                      {invoice.status === 'paid' ? 'Lunas' : 'Belum Bayar'}
                    </span>
                  {/if}
                  <svg class="w-5 h-5 text-gray-400 transition-transform duration-200 {expandedVisit === visit.visit_id ? 'rotate-180' : ''}" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="m19.5 8.25-7.5 7.5-7.5-7.5" />
                  </svg>
                </div>
              </button>

              {#if expandedVisit === visit.visit_id}
                <div class="border-t border-gray-100 p-5 bg-gray-50/50 space-y-5">
                  <!-- Info Penanggung & Keterangan -->
                  <div class="grid grid-cols-2 sm:grid-cols-4 gap-3 bg-white p-3.5 rounded-lg border border-gray-200 text-xs">
                    <div>
                      <span class="text-gray-400 block">Penanggung Biaya</span>
                      <span class="font-semibold text-gray-800">{visit.payors?.name || '-'}</span>
                    </div>
                    <div>
                      <span class="text-gray-400 block">Jenis Kunjungan</span>
                      <span class="font-semibold text-gray-800">{VISIT_TYPES[visit.visit_type] || visit.visit_type}</span>
                    </div>
                    <div>
                      <span class="text-gray-400 block">Status Keluar</span>
                      <span class="font-semibold text-gray-800">{visit.status_keluar === '1' ? `Pulang (${formatDateTime(visit.exit_date)})` : 'Masih / Proses'}</span>
                    </div>
                    <div>
                      <span class="text-gray-400 block">Catatan Pendaftaran</span>
                      <span class="font-semibold text-gray-800">{visit.description || '-'}</span>
                    </div>
                  </div>

                  <!-- Asesmen & Tanda Vital -->
                  {#if latestAssessment}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Asesmen &amp; Tanda Vital</h4>
                      <div class="bg-white rounded-lg border border-gray-200 p-4 space-y-3">
                        <div class="grid grid-cols-3 sm:grid-cols-5 lg:grid-cols-9 gap-3 text-xs">
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">TD (mmHg)</span><strong class="text-gray-900">{latestAssessment.blood_pressure_sistolik || '-'}/{latestAssessment.blood_pressure_diastolik || '-'}</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">Nadi</span><strong class="text-gray-900">{latestAssessment.heart_rate || '-'} x/m</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">Suhu</span><strong class="text-gray-900">{latestAssessment.temperature || '-'} °C</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">RR</span><strong class="text-gray-900">{latestAssessment.respiratory_rate || '-'} x/m</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">SpO2</span><strong class="text-gray-900">{latestAssessment.spo2 || '-'}%</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">GCS</span><strong class="text-gray-900">{latestAssessment.gcs || '-'}</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">TB</span><strong class="text-gray-900">{latestAssessment.height || '-'} cm</strong></div>
                          <div class="p-2 rounded bg-gray-50"><span class="text-gray-400 block">BB</span><strong class="text-gray-900">{latestAssessment.weight || '-'} kg</strong></div>
                        </div>
                        {#if latestAssessment.subjective || latestAssessment.objective}
                          <div class="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs pt-2 border-t border-gray-100">
                            <div>
                              <span class="text-gray-400 font-semibold block mb-0.5">Keluhan Utama (Subyektif)</span>
                              <p class="text-gray-700 whitespace-pre-line">{latestAssessment.subjective || '-'}</p>
                            </div>
                            <div>
                              <span class="text-gray-400 font-semibold block mb-0.5">Pemeriksaan Fisik (Obyektif)</span>
                              <p class="text-gray-700 whitespace-pre-line">{latestAssessment.objective || '-'}</p>
                            </div>
                          </div>
                        {/if}
                      </div>
                    </div>
                  {/if}

                  <!-- CPPT / SOAP -->
                  {#if visit.cppt && visit.cppt.length > 0}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Catatan Perkembangan Pasien (CPPT)</h4>
                      <div class="space-y-2">
                        {#each visit.cppt as c}
                          <div class="bg-white rounded-lg border border-gray-200 p-3 text-xs space-y-1.5">
                            <p class="text-gray-400 font-medium">{formatDateTime(c.waktu_masuk || c.created_at)}</p>
                            <div class="grid grid-cols-1 sm:grid-cols-2 gap-2">
                              <div><strong class="text-gray-600">S:</strong> {c.subyektif || '-'}</div>
                              <div><strong class="text-gray-600">O:</strong> {c.obyektif || '-'}</div>
                              <div><strong class="text-gray-600">A:</strong> {c.assessment || '-'}</div>
                              <div><strong class="text-gray-600">P:</strong> {c.planning || '-'}</div>
                            </div>
                          </div>
                        {/each}
                      </div>
                    </div>
                  {/if}

                  <!-- Diagnosa -->
                  {#if visit.patient_diagnoses && visit.patient_diagnoses.length > 0}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Diagnosa (ICD-10)</h4>
                      <div class="flex flex-wrap gap-2">
                        {#each visit.patient_diagnoses as pd}
                          <span class="badge badge-info">
                            {pd.diagnoses?.code} - {pd.diagnoses?.name}
                            <span class="text-xs opacity-70 ml-1">({pd.diagnosis_type})</span>
                          </span>
                        {/each}
                      </div>
                    </div>
                  {/if}

                  <!-- Tindakan & Tagihan -->
                  {#if (visit.treatment_bills && visit.treatment_bills.length > 0) || invoice}
                    <div>
                      <div class="flex items-center justify-between mb-2">
                        <h4 class="text-sm font-semibold text-gray-800">Tindakan &amp; Tagihan</h4>
                        {#if invoice}
                          <span class="text-xs font-mono text-gray-600">
                            Invoice: <strong>{invoice.invoice_id}</strong> ({invoice.status === 'paid' ? `Lunas - ${formatCurrency(invoice.net_amount)}` : `Tagihan - ${formatCurrency(invoice.net_amount)}`})
                          </span>
                        {/if}
                      </div>
                      <div class="bg-white rounded-lg border border-gray-200 overflow-hidden">
                        <table class="w-full text-xs">
                          <thead class="bg-gray-50">
                            <tr>
                              <th class="px-3 py-2 text-left text-gray-500 font-semibold">Tindakan / Layanan</th>
                              <th class="px-3 py-2 text-left text-gray-500 font-semibold">Kategori</th>
                              <th class="px-3 py-2 text-right text-gray-500 font-semibold">Qty</th>
                              <th class="px-3 py-2 text-right text-gray-500 font-semibold">Subtotal</th>
                            </tr>
                          </thead>
                          <tbody class="divide-y divide-gray-100">
                            {#each visit.treatment_bills || [] as bill}
                              <tr>
                                <td class="px-3 py-2 font-medium text-gray-800">{bill.tariffs?.name || bill.description || '-'}</td>
                                <td class="px-3 py-2 text-gray-500">{bill.tariffs?.category || '-'}</td>
                                <td class="px-3 py-2 text-right">{bill.quantity}</td>
                                <td class="px-3 py-2 text-right font-semibold">{formatCurrency(bill.amount)}</td>
                              </tr>
                            {/each}
                            <tr class="bg-gray-50 font-semibold">
                              <td colspan="3" class="px-3 py-2 text-right text-gray-700">Total Tindakan</td>
                              <td class="px-3 py-2 text-right text-emerald-700">{formatCurrency(totalBills)}</td>
                            </tr>
                          </tbody>
                        </table>
                      </div>
                    </div>
                  {/if}

                  <!-- Laboratorium -->
                  {#if visit.lab_orders && visit.lab_orders.length > 0}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Pemeriksaan Laboratorium</h4>
                      <div class="space-y-2">
                        {#each visit.lab_orders as lo}
                          <div class="bg-white rounded-lg border border-gray-200 p-3 text-xs">
                            <div class="flex items-center justify-between mb-2">
                              <span class="font-semibold text-gray-800">{lo.test_name} <span class="text-gray-400 font-normal">({lo.category || '-'})</span></span>
                              <span class="badge {lo.status === 'completed' ? 'badge-success' : lo.status === 'cancelled' ? 'badge-danger' : 'badge-warning'}">
                                {lo.status === 'completed' ? 'Selesai' : lo.status === 'cancelled' ? 'Batal' : 'Proses'}
                              </span>
                            </div>
                            {#if lo.lab_analysis && lo.lab_analysis.length > 0}
                              <div class="divide-y divide-gray-100 border-t border-gray-100 pt-1">
                                {#each lo.lab_analysis as la}
                                  <div class="py-1 flex justify-between items-center">
                                    <span class="text-gray-600">{la.analysis_name} <span class="text-gray-400">(Normal: {la.normal_value || '-'})</span></span>
                                    <span class="font-semibold {la.flag === 'high' || la.flag === 'low' ? 'text-red-600' : 'text-gray-900'}">
                                      {la.result || '-'} {la.unit || ''} {la.flag ? `[${la.flag}]` : ''}
                                    </span>
                                  </div>
                                {/each}
                              </div>
                            {/if}
                          </div>
                        {/each}
                      </div>
                    </div>
                  {/if}

                  <!-- Radiologi -->
                  {#if visit.radiology_orders && visit.radiology_orders.length > 0}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Pemeriksaan Radiologi</h4>
                      <div class="space-y-2">
                        {#each visit.radiology_orders as ro}
                          <div class="bg-white rounded-lg border border-gray-200 p-3 text-xs space-y-1">
                            <div class="flex items-center justify-between">
                              <span class="font-semibold text-gray-800">{ro.test_name} <span class="text-gray-400 font-normal">({ro.modality || ro.category || 'Radiologi'})</span></span>
                              <span class="badge {ro.status === 'completed' ? 'badge-success' : ro.status === 'cancelled' ? 'badge-danger' : 'badge-warning'}">
                                {ro.status === 'completed' ? 'Selesai' : ro.status === 'cancelled' ? 'Batal' : 'Proses'}
                              </span>
                            </div>
                            {#if ro.findings}
                              <p class="text-gray-700"><span class="font-semibold">Bacaan:</span> {ro.findings}</p>
                            {/if}
                            {#if ro.impression}
                              <p class="text-indigo-700 font-medium"><span class="font-semibold">Kesan:</span> {ro.impression}</p>
                            {/if}
                          </div>
                        {/each}
                      </div>
                    </div>
                  {/if}

                  <!-- Resep Obat -->
                  {#if visit.prescriptions && visit.prescriptions.length > 0}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Resep Obat</h4>
                      {#each visit.prescriptions as prescription}
                        <div class="bg-white rounded-lg border border-gray-200 p-3 mb-2">
                          <div class="flex items-center justify-between gap-2 mb-2">
                            <span class="badge {prescription.status === 'dispensed' ? 'badge-success' : prescription.status === 'cancelled' ? 'badge-danger' : 'badge-warning'}">
                              {prescription.status === 'dispensed' ? 'Sudah Diambil' : prescription.status === 'cancelled' ? 'Dibatalkan' : 'Menunggu Farmasi'}
                            </span>
                            <span class="text-xs text-gray-500">{formatDateTime(prescription.created_at)}</span>
                          </div>
                          {#if prescription.prescription_items && prescription.prescription_items.length > 0}
                            <div class="divide-y divide-gray-100">
                              {#each prescription.prescription_items as item}
                                <div class="py-1.5 flex flex-wrap items-center justify-between gap-2 text-xs">
                                  <span class="font-medium text-gray-800">{item.drugs?.name || '-'}</span>
                                  <span class="text-gray-500">
                                    {item.quantity} {item.drugs?.unit || 'tablet'} &bull; Dosis: {item.dosage || '-'} &bull; Frekuensi: {item.frequency || '-'} &bull; Durasi: {item.duration || '-'}
                                  </span>
                                </div>
                              {/each}
                            </div>
                          {/if}
                        </div>
                      {/each}
                    </div>
                  {/if}

                  <!-- Rawat Inap (jika pernah dirawat inap pada kunjungan ini) -->
                  {#if admission}
                    <div>
                      <h4 class="text-sm font-semibold text-gray-800 mb-2">Riwayat Rawat Inap</h4>
                      <div class="bg-white rounded-lg border border-purple-200 p-4 text-xs space-y-3">
                        <div class="grid grid-cols-2 sm:grid-cols-4 gap-3">
                          <div>
                            <span class="text-gray-400 block">Kamar / Bed</span>
                            <strong class="text-gray-900">{admission.inpatient_beds?.inpatient_rooms?.name || '-'} - Bed {admission.inpatient_beds?.bed_number || '-'}</strong>
                          </div>
                          <div>
                            <span class="text-gray-400 block">Tanggal Masuk</span>
                            <strong class="text-gray-900">{formatDateTime(admission.admission_date)}</strong>
                          </div>
                          <div>
                            <span class="text-gray-400 block">Tanggal Pulang</span>
                            <strong class="text-gray-900">{admission.discharge_date ? formatDateTime(admission.discharge_date) : 'Masih dirawat'}</strong>
                          </div>
                          <div>
                            <span class="text-gray-400 block">Kondisi Pulang</span>
                            <strong class="text-gray-900">{DISCHARGE_CONDITIONS[admission.discharge_condition] || admission.status}</strong>
                          </div>
                        </div>
                        {#if admission.discharge_summary}
                          <div class="pt-2 border-t border-gray-100">
                            <span class="text-gray-400 block font-semibold">Ringkasan Kepulangan</span>
                            <p class="text-gray-700 mt-0.5 whitespace-pre-line">{admission.discharge_summary}</p>
                          </div>
                        {/if}
                        {#if admission.nursing_care_plans && admission.nursing_care_plans.length > 0}
                          <div class="pt-2 border-t border-gray-100">
                            <span class="text-gray-400 block font-semibold mb-1">Ringkasan Asuhan Keperawatan ({admission.nursing_care_plans.length} catatan)</span>
                            <div class="space-y-1">
                              {#each admission.nursing_care_plans.slice(0, 3) as ncp}
                                <p class="text-gray-600">• [{formatDate(ncp.care_date)} - {ncp.shift}] {ncp.nursing_diagnosis || ncp.evaluation || '-'}</p>
                              {/each}
                            </div>
                          </div>
                        {/if}
                      </div>
                    </div>
                  {/if}
                </div>
              {/if}
            </div>
          {/each}
        </div>
      {/if}
    </div>
  </div>
{/if}

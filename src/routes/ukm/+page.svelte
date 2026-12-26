<script>
  import { onMount } from "svelte";
  import { supabase } from "$lib/supabase";
  import { getCurrentUser } from "$lib/auth";
  import { calculateBmiAndNutritionStatus } from "$lib/utils/ukmNutrition";

  let activeTab = $state("kia");
  let loading = $state(true);
  let saving = $state(false);
  let errorMsg = $state("");
  let successMsg = $state("");
  let currentUser = $state(null);

  let kiaRecords = $state([]);
  let immunizationRecords = $state([]);
  let nutritionRecords = $state([]);
  let p2pRecords = $state([]);

  const today = new Date().toISOString().slice(0, 10);

  let kiaForm = $state({
    patient_name: "",
    visit_date: today,
    anc_visit_type: "K1",
    gestational_age_weeks: "",
    tfu_cm: "",
    djj_bpm: "",
    blood_pressure: "",
    high_risk: false,
    risk_notes: "",
    kb_method: "",
    notes: "",
  });

  let immForm = $state({
    child_name: "",
    age_months: "",
    immunization_date: today,
    vaccine_type: "HB0",
    dose_number: 1,
    batch_number: "",
    administration_site: "Paha Kanan",
    kipi_notes: "",
  });

  let nutForm = $state({
    child_name: "",
    posyandu_name: "",
    measurement_date: today,
    age_months: "",
    weight_kg: "",
    height_cm: "",
    lila_cm: "",
    pmt_given: false,
    vit_a_given: false,
    notes: "",
  });

  let p2pForm = $state({
    patient_name: "",
    report_date: today,
    disease_type: "TB",
    village_area: "",
    case_status: "Suspek",
    klb_status: false,
    action_taken: "",
    notes: "",
  });

  const nutritionPreview = $derived(
    calculateBmiAndNutritionStatus(
      nutForm.weight_kg,
      nutForm.height_cm,
      nutForm.age_months === "" ? null : nutForm.age_months,
    ),
  );

  const tabs = [
    { id: "kia", label: "KIA / ANC & KB" },
    { id: "imunisasi", label: "Imunisasi" },
    { id: "posyandu", label: "Posyandu & Gizi / Stunting" },
    { id: "p2p", label: "P2P & Surveilans" },
  ];

  async function loadAllData() {
    loading = true;
    errorMsg = "";
    try {
      const [kiaRes, immRes, nutRes, p2pRes] = await Promise.all([
        supabase.from("ukm_kia_anc").select("*").order("visit_date", { ascending: false }).limit(50),
        supabase.from("ukm_immunizations").select("*").order("immunization_date", { ascending: false }).limit(50),
        supabase.from("ukm_nutrition_posyandu").select("*").order("measurement_date", { ascending: false }).limit(50),
        supabase.from("ukm_p2p_surveillance").select("*").order("report_date", { ascending: false }).limit(50),
      ]);

      if (kiaRes.error) throw kiaRes.error;
      if (immRes.error) throw immRes.error;
      if (nutRes.error) throw nutRes.error;
      if (p2pRes.error) throw p2pRes.error;

      kiaRecords = kiaRes.data || [];
      immunizationRecords = immRes.data || [];
      nutritionRecords = nutRes.data || [];
      p2pRecords = p2pRes.data || [];
    } catch (err) {
      errorMsg = err?.message || "Gagal memuat data UKM.";
    } finally {
      loading = false;
    }
  }

  onMount(async () => {
    currentUser = await getCurrentUser();
    await loadAllData();
  });

  function clearFeedback() {
    errorMsg = "";
    successMsg = "";
  }

  async function submitKia(e) {
    e.preventDefault();
    clearFeedback();
    if (!kiaForm.patient_name.trim()) {
      errorMsg = "Nama ibu/peserta wajib diisi.";
      return;
    }
    saving = true;
    try {
      const payload = {
        patient_name: kiaForm.patient_name.trim(),
        visit_date: kiaForm.visit_date || today,
        anc_visit_type: kiaForm.anc_visit_type,
        gestational_age_weeks: kiaForm.gestational_age_weeks !== "" ? Number(kiaForm.gestational_age_weeks) : null,
        tfu_cm: kiaForm.tfu_cm !== "" ? Number(kiaForm.tfu_cm) : null,
        djj_bpm: kiaForm.djj_bpm !== "" ? Number(kiaForm.djj_bpm) : null,
        blood_pressure: kiaForm.blood_pressure.trim() || null,
        high_risk: Boolean(kiaForm.high_risk),
        risk_notes: kiaForm.risk_notes.trim() || null,
        kb_method: kiaForm.kb_method.trim() || null,
        notes: kiaForm.notes.trim() || null,
        created_by: currentUser?.id || null,
      };
      const { error } = await supabase.from("ukm_kia_anc").insert(payload);
      if (error) throw error;
      successMsg = "Data KIA / ANC & KB berhasil disimpan.";
      kiaForm = {
        patient_name: "",
        visit_date: today,
        anc_visit_type: "K1",
        gestational_age_weeks: "",
        tfu_cm: "",
        djj_bpm: "",
        blood_pressure: "",
        high_risk: false,
        risk_notes: "",
        kb_method: "",
        notes: "",
      };
      await loadAllData();
    } catch (err) {
      errorMsg = err?.message || "Gagal menyimpan data KIA.";
    } finally {
      saving = false;
    }
  }

  async function submitImmunization(e) {
    e.preventDefault();
    clearFeedback();
    if (!immForm.child_name.trim()) {
      errorMsg = "Nama anak/sasaran wajib diisi.";
      return;
    }
    saving = true;
    try {
      const payload = {
        child_name: immForm.child_name.trim(),
        age_months: immForm.age_months !== "" ? Number(immForm.age_months) : null,
        immunization_date: immForm.immunization_date || today,
        vaccine_type: immForm.vaccine_type,
        dose_number: Number(immForm.dose_number) || 1,
        batch_number: immForm.batch_number.trim() || null,
        administration_site: immForm.administration_site.trim() || null,
        kipi_notes: immForm.kipi_notes.trim() || null,
        created_by: currentUser?.id || null,
      };
      const { error } = await supabase.from("ukm_immunizations").insert(payload);
      if (error) throw error;
      successMsg = "Data imunisasi berhasil disimpan.";
      immForm = {
        child_name: "",
        age_months: "",
        immunization_date: today,
        vaccine_type: "HB0",
        dose_number: 1,
        batch_number: "",
        administration_site: "Paha Kanan",
        kipi_notes: "",
      };
      await loadAllData();
    } catch (err) {
      errorMsg = err?.message || "Gagal menyimpan data imunisasi.";
    } finally {
      saving = false;
    }
  }

  async function submitNutrition(e) {
    e.preventDefault();
    clearFeedback();
    if (!nutForm.child_name.trim()) {
      errorMsg = "Nama balita/peserta wajib diisi.";
      return;
    }
    if (!nutritionPreview.valid) {
      errorMsg = "Berat badan dan tinggi badan harus lebih dari 0 untuk menghitung status gizi.";
      return;
    }
    saving = true;
    try {
      const payload = {
        child_name: nutForm.child_name.trim(),
        posyandu_name: nutForm.posyandu_name.trim() || null,
        measurement_date: nutForm.measurement_date || today,
        age_months: nutForm.age_months !== "" ? Number(nutForm.age_months) : null,
        weight_kg: Number(nutForm.weight_kg),
        height_cm: Number(nutForm.height_cm),
        lila_cm: nutForm.lila_cm !== "" ? Number(nutForm.lila_cm) : null,
        bmi: nutritionPreview.bmi,
        nutrition_status: nutritionPreview.status,
        pmt_given: Boolean(nutForm.pmt_given),
        vit_a_given: Boolean(nutForm.vit_a_given),
        notes: nutForm.notes.trim() || null,
        created_by: currentUser?.id || null,
      };
      const { error } = await supabase.from("ukm_nutrition_posyandu").insert(payload);
      if (error) throw error;
      successMsg = "Data Posyandu & Gizi berhasil disimpan.";
      nutForm = {
        child_name: "",
        posyandu_name: "",
        measurement_date: today,
        age_months: "",
        weight_kg: "",
        height_cm: "",
        lila_cm: "",
        pmt_given: false,
        vit_a_given: false,
        notes: "",
      };
      await loadAllData();
    } catch (err) {
      errorMsg = err?.message || "Gagal menyimpan data gizi.";
    } finally {
      saving = false;
    }
  }

  async function submitP2p(e) {
    e.preventDefault();
    clearFeedback();
    if (!p2pForm.patient_name.trim()) {
      errorMsg = "Nama pasien/kasus wajib diisi.";
      return;
    }
    saving = true;
    try {
      const payload = {
        patient_name: p2pForm.patient_name.trim(),
        report_date: p2pForm.report_date || today,
        disease_type: p2pForm.disease_type,
        village_area: p2pForm.village_area.trim() || null,
        case_status: p2pForm.case_status,
        klb_status: Boolean(p2pForm.klb_status),
        action_taken: p2pForm.action_taken.trim() || null,
        notes: p2pForm.notes.trim() || null,
        created_by: currentUser?.id || null,
      };
      const { error } = await supabase.from("ukm_p2p_surveillance").insert(payload);
      if (error) throw error;
      successMsg = "Laporan P2P & Surveilans berhasil disimpan.";
      p2pForm = {
        patient_name: "",
        report_date: today,
        disease_type: "TB",
        village_area: "",
        case_status: "Suspek",
        klb_status: false,
        action_taken: "",
        notes: "",
      };
      await loadAllData();
    } catch (err) {
      errorMsg = err?.message || "Gagal menyimpan data P2P.";
    } finally {
      saving = false;
    }
  }

  function statusBadgeClass(status) {
    if (status === "Gizi Baik") return "bg-emerald-50 text-emerald-700 border-emerald-200";
    if (status === "Gizi Kurang") return "bg-amber-50 text-amber-700 border-amber-200";
    if (status === "Gizi Lebih") return "bg-orange-50 text-orange-700 border-orange-200";
    if (status === "Obesitas") return "bg-red-50 text-red-700 border-red-200";
    return "bg-gray-50 text-gray-600 border-gray-200";
  }
</script>

<div class="space-y-6">
  <!-- Header -->
  <div class="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
    <div>
      <h1 class="text-2xl font-bold tracking-tight text-gray-900">
        UKM Esensial (Kesehatan Masyarakat)
      </h1>
      <p class="text-sm text-gray-500">
        Pencatatan KIA/ANC & KB, Imunisasi Dasar Lengkap (IDL), Posyandu/Gizi, dan Surveilans P2P.
      </p>
    </div>
    <button
      type="button"
      onclick={loadAllData}
      class="inline-flex items-center gap-2 rounded-lg border border-gray-200 bg-white px-3.5 py-2 text-sm font-medium text-gray-700 shadow-sm hover:bg-gray-50"
    >
      Muat Ulang Data
    </button>
  </div>

  <!-- Summary Cards -->
  <div class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
    <div class="rounded-xl border border-gray-200/80 bg-white p-4 shadow-sm">
      <p class="text-xs font-medium uppercase tracking-wider text-gray-500">Kohort KIA / ANC</p>
      <p class="mt-1 text-2xl font-bold text-primary-700">{kiaRecords.length}</p>
      <p class="mt-0.5 text-xs text-gray-500">
        Risiko tinggi: {kiaRecords.filter((r) => r.high_risk).length}
      </p>
    </div>
    <div class="rounded-xl border border-gray-200/80 bg-white p-4 shadow-sm">
      <p class="text-xs font-medium uppercase tracking-wider text-gray-500">Imunisasi (IDL)</p>
      <p class="mt-1 text-2xl font-bold text-emerald-700">{immunizationRecords.length}</p>
      <p class="mt-0.5 text-xs text-gray-500">Catatan vaksinasi tercatat</p>
    </div>
    <div class="rounded-xl border border-gray-200/80 bg-white p-4 shadow-sm">
      <p class="text-xs font-medium uppercase tracking-wider text-gray-500">Posyandu & Gizi</p>
      <p class="mt-1 text-2xl font-bold text-sky-700">{nutritionRecords.length}</p>
      <p class="mt-0.5 text-xs text-gray-500">
        Gizi kurang: {nutritionRecords.filter((r) => r.nutrition_status === "Gizi Kurang").length}
      </p>
    </div>
    <div class="rounded-xl border border-gray-200/80 bg-white p-4 shadow-sm">
      <p class="text-xs font-medium uppercase tracking-wider text-gray-500">Surveilans P2P</p>
      <p class="mt-1 text-2xl font-bold text-rose-700">{p2pRecords.length}</p>
      <p class="mt-0.5 text-xs text-gray-500">
        Status KLB: {p2pRecords.filter((r) => r.klb_status).length}
      </p>
    </div>
  </div>

  <!-- Alerts -->
  {#if errorMsg}
    <div class="rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
      {errorMsg}
    </div>
  {/if}
  {#if successMsg}
    <div class="rounded-xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
      {successMsg}
    </div>
  {/if}

  <!-- Tabs -->
  <div class="border-b border-gray-200">
    <nav class="-mb-px flex flex-wrap gap-2" aria-label="Tab Modul UKM">
      {#each tabs as tab}
        <button
          type="button"
          onclick={() => {
            activeTab = tab.id;
            clearFeedback();
          }}
          class="rounded-t-lg border-b-2 px-4 py-2.5 text-sm font-semibold transition-colors {activeTab === tab.id
            ? 'border-primary-600 bg-primary-50/60 text-primary-700'
            : 'border-transparent text-gray-500 hover:border-gray-300 hover:text-gray-700'}"
        >
          {tab.label}
        </button>
      {/each}
    </nav>
  </div>

  <!-- Tab 1: KIA / ANC & KB -->
  {#if activeTab === "kia"}
    <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
      <form onsubmit={submitKia} class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm space-y-4">
        <h2 class="text-base font-bold text-gray-900">Input Kohort KIA / ANC & KB</h2>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-name">Nama Ibu / Peserta *</label>
          <input id="kia-name" type="text" required bind:value={kiaForm.patient_name} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Contoh: Ny. Siti Aminah" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-date">Tanggal Kunjungan</label>
            <input id="kia-date" type="date" bind:value={kiaForm.visit_date} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-type">Jenis Kunjungan</label>
            <select id="kia-type" bind:value={kiaForm.anc_visit_type} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm">
              <option value="K1">K1 (Trimester 1)</option>
              <option value="K2">K2</option>
              <option value="K3">K3</option>
              <option value="K4">K4</option>
              <option value="K5">K5</option>
              <option value="K6">K6</option>
              <option value="KB">Layanan KB</option>
            </select>
          </div>
        </div>
        <div class="grid grid-cols-3 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-uk">UK (mgg)</label>
            <input id="kia-uk" type="number" min="0" max="45" bind:value={kiaForm.gestational_age_weeks} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-tfu">TFU (cm)</label>
            <input id="kia-tfu" type="number" step="0.1" min="0" bind:value={kiaForm.tfu_cm} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-djj">DJJ (bpm)</label>
            <input id="kia-djj" type="number" min="0" bind:value={kiaForm.djj_bpm} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-bp">Tekanan Darah</label>
            <input id="kia-bp" type="text" bind:value={kiaForm.blood_pressure} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="120/80" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-kb">Metode KB</label>
            <input id="kia-kb" type="text" bind:value={kiaForm.kb_method} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Suntik / IUD / Pil" />
          </div>
        </div>
        <label class="flex items-center gap-2 text-sm font-medium text-rose-700">
          <input type="checkbox" bind:checked={kiaForm.high_risk} class="rounded border-gray-300 text-rose-600" />
          Tandai Kehamilan Risiko Tinggi (Resti)
        </label>
        {#if kiaForm.high_risk}
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="kia-risk">Faktor Risiko</label>
            <input id="kia-risk" type="text" bind:value={kiaForm.risk_notes} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Hipertensi, Anemia, KEK..." />
          </div>
        {/if}
        <button type="submit" disabled={saving} class="w-full rounded-lg bg-primary-600 px-4 py-2 text-sm font-semibold text-white hover:bg-primary-700 disabled:opacity-50">
          {saving ? "Menyimpan..." : "Simpan Data KIA"}
        </button>
      </form>

      <div class="lg:col-span-2 rounded-xl border border-gray-200 bg-white p-5 shadow-sm overflow-x-auto">
        <h2 class="text-base font-bold text-gray-900 mb-3">Register Kohort KIA / ANC & KB</h2>
        {#if loading}
          <p class="text-sm text-gray-500">Memuat data...</p>
        {:else if kiaRecords.length === 0}
          <p class="text-sm text-gray-500">Belum ada catatan KIA/ANC.</p>
        {:else}
          <table class="w-full text-left text-sm">
            <thead class="border-b border-gray-200 text-xs uppercase text-gray-500">
              <tr>
                <th class="py-2 pr-3">Tanggal</th>
                <th class="py-2 pr-3">Nama</th>
                <th class="py-2 pr-3">Kunjungan</th>
                <th class="py-2 pr-3">TFU / DJJ</th>
                <th class="py-2 pr-3">Status</th>
                <th class="py-2">KB</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              {#each kiaRecords as row}
                <tr>
                  <td class="py-2.5 pr-3 whitespace-nowrap text-gray-600">{row.visit_date}</td>
                  <td class="py-2.5 pr-3 font-medium text-gray-900">{row.patient_name}</td>
                  <td class="py-2.5 pr-3"><span class="rounded-full bg-primary-50 px-2 py-0.5 text-xs font-semibold text-primary-700">{row.anc_visit_type}</span></td>
                  <td class="py-2.5 pr-3 text-gray-600">{row.tfu_cm ?? "-"} cm / {row.djj_bpm ?? "-"} bpm</td>
                  <td class="py-2.5 pr-3">
                    {#if row.high_risk}
                      <span class="rounded-full bg-rose-50 px-2 py-0.5 text-xs font-semibold text-rose-700 border border-rose-200">Risiko Tinggi</span>
                    {:else}
                      <span class="rounded-full bg-emerald-50 px-2 py-0.5 text-xs font-semibold text-emerald-700 border border-emerald-200">Normal</span>
                    {/if}
                  </td>
                  <td class="py-2.5 text-gray-600">{row.kb_method || "-"}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      </div>
    </div>
  {/if}

  <!-- Tab 2: Imunisasi -->
  {#if activeTab === "imunisasi"}
    <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
      <form onsubmit={submitImmunization} class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm space-y-4">
        <h2 class="text-base font-bold text-gray-900">Input Imunisasi Dasar Lengkap (IDL)</h2>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-name">Nama Anak / Sasaran *</label>
          <input id="imm-name" type="text" required bind:value={immForm.child_name} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Contoh: An. Budi Pratama" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-age">Usia (Bulan)</label>
            <input id="imm-age" type="number" min="0" bind:value={immForm.age_months} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-date">Tanggal</label>
            <input id="imm-date" type="date" bind:value={immForm.immunization_date} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-vax">Jenis Vaksin</label>
            <select id="imm-vax" bind:value={immForm.vaccine_type} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm">
              <option value="HB0">HB0</option>
              <option value="BCG">BCG</option>
              <option value="Polio">Polio</option>
              <option value="DPT-HB-Hib">DPT-HB-Hib</option>
              <option value="Campak/MR">Campak/MR</option>
              <option value="Lainnya">Lainnya</option>
            </select>
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-dose">Dosis Ke-</label>
            <input id="imm-dose" type="number" min="1" max="5" bind:value={immForm.dose_number} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-batch">No. Batch Vaksin</label>
            <input id="imm-batch" type="text" bind:value={immForm.batch_number} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="BTH-2026-01" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-site">Lokasi Suntik</label>
            <input id="imm-site" type="text" bind:value={immForm.administration_site} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="imm-kipi">Catatan KIPI</label>
          <input id="imm-kipi" type="text" bind:value={immForm.kipi_notes} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Tidak ada / demam ringan" />
        </div>
        <button type="submit" disabled={saving} class="w-full rounded-lg bg-primary-600 px-4 py-2 text-sm font-semibold text-white hover:bg-primary-700 disabled:opacity-50">
          {saving ? "Menyimpan..." : "Simpan Imunisasi"}
        </button>
      </form>

      <div class="lg:col-span-2 rounded-xl border border-gray-200 bg-white p-5 shadow-sm overflow-x-auto">
        <h2 class="text-base font-bold text-gray-900 mb-3">Register Imunisasi</h2>
        {#if loading}
          <p class="text-sm text-gray-500">Memuat data...</p>
        {:else if immunizationRecords.length === 0}
          <p class="text-sm text-gray-500">Belum ada catatan imunisasi.</p>
        {:else}
          <table class="w-full text-left text-sm">
            <thead class="border-b border-gray-200 text-xs uppercase text-gray-500">
              <tr>
                <th class="py-2 pr-3">Tanggal</th>
                <th class="py-2 pr-3">Nama Anak</th>
                <th class="py-2 pr-3">Usia</th>
                <th class="py-2 pr-3">Vaksin</th>
                <th class="py-2 pr-3">Batch</th>
                <th class="py-2">KIPI</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              {#each immunizationRecords as row}
                <tr>
                  <td class="py-2.5 pr-3 whitespace-nowrap text-gray-600">{row.immunization_date}</td>
                  <td class="py-2.5 pr-3 font-medium text-gray-900">{row.child_name}</td>
                  <td class="py-2.5 pr-3 text-gray-600">{row.age_months ?? "-"} bln</td>
                  <td class="py-2.5 pr-3"><span class="rounded-full bg-emerald-50 px-2 py-0.5 text-xs font-semibold text-emerald-700">{row.vaccine_type} #{row.dose_number}</span></td>
                  <td class="py-2.5 pr-3 font-mono text-xs text-gray-600">{row.batch_number || "-"}</td>
                  <td class="py-2.5 text-gray-600">{row.kipi_notes || "-"}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      </div>
    </div>
  {/if}

  <!-- Tab 3: Posyandu & Gizi / Stunting -->
  {#if activeTab === "posyandu"}
    <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
      <form onsubmit={submitNutrition} class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm space-y-4">
        <h2 class="text-base font-bold text-gray-900">Input Antropometri Posyandu & Gizi</h2>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-name">Nama Balita / Peserta *</label>
          <input id="nut-name" type="text" required bind:value={nutForm.child_name} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Contoh: An. Nadia Putri" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-pos">Nama Posyandu</label>
            <input id="nut-pos" type="text" bind:value={nutForm.posyandu_name} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Posyandu Melati 1" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-date">Tanggal Ukur</label>
            <input id="nut-date" type="date" bind:value={nutForm.measurement_date} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-bb">Berat Badan (kg) *</label>
            <input id="nut-bb" type="number" step="0.1" min="0.1" required bind:value={nutForm.weight_kg} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-tb">Tinggi/Panjang (cm) *</label>
            <input id="nut-tb" type="number" step="0.1" min="1" required bind:value={nutForm.height_cm} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-age">Usia (Bulan)</label>
            <input id="nut-age" type="number" min="0" bind:value={nutForm.age_months} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="nut-lila">LILA (cm)</label>
            <input id="nut-lila" type="number" step="0.1" min="0" bind:value={nutForm.lila_cm} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
        </div>

        <!-- Auto BMI & Nutrition Status Preview -->
        <div class="rounded-lg border border-sky-200 bg-sky-50/70 p-3">
          <p class="text-xs font-semibold text-sky-900">Kalkulasi Otomatis IMT & Status Gizi</p>
          <div class="mt-1 flex items-center justify-between text-sm">
            <span class="text-sky-800">IMT: <strong>{nutritionPreview.valid ? nutritionPreview.bmi : "-"}</strong></span>
            <span class="rounded-full border px-2.5 py-0.5 text-xs font-semibold {statusBadgeClass(nutritionPreview.status)}">
              {nutritionPreview.status}
            </span>
          </div>
        </div>

        <div class="flex flex-wrap gap-4">
          <label class="flex items-center gap-2 text-sm text-gray-700">
            <input type="checkbox" bind:checked={nutForm.pmt_given} class="rounded border-gray-300 text-primary-600" />
            Diberikan PMT
          </label>
          <label class="flex items-center gap-2 text-sm text-gray-700">
            <input type="checkbox" bind:checked={nutForm.vit_a_given} class="rounded border-gray-300 text-primary-600" />
            Diberikan Vitamin A
          </label>
        </div>

        <button type="submit" disabled={saving || !nutritionPreview.valid} class="w-full rounded-lg bg-primary-600 px-4 py-2 text-sm font-semibold text-white hover:bg-primary-700 disabled:opacity-50">
          {saving ? "Menyimpan..." : "Simpan Data Gizi"}
        </button>
      </form>

      <div class="lg:col-span-2 rounded-xl border border-gray-200 bg-white p-5 shadow-sm overflow-x-auto">
        <h2 class="text-base font-bold text-gray-900 mb-3">Register Posyandu & Pemantauan Gizi</h2>
        {#if loading}
          <p class="text-sm text-gray-500">Memuat data...</p>
        {:else if nutritionRecords.length === 0}
          <p class="text-sm text-gray-500">Belum ada data antropometri.</p>
        {:else}
          <table class="w-full text-left text-sm">
            <thead class="border-b border-gray-200 text-xs uppercase text-gray-500">
              <tr>
                <th class="py-2 pr-3">Tanggal</th>
                <th class="py-2 pr-3">Nama</th>
                <th class="py-2 pr-3">BB / TB / LILA</th>
                <th class="py-2 pr-3">IMT</th>
                <th class="py-2 pr-3">Status Gizi</th>
                <th class="py-2">Intervensi</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              {#each nutritionRecords as row}
                <tr>
                  <td class="py-2.5 pr-3 whitespace-nowrap text-gray-600">{row.measurement_date}</td>
                  <td class="py-2.5 pr-3 font-medium text-gray-900">
                    {row.child_name}
                    {#if row.posyandu_name}
                      <span class="block text-xs text-gray-400">{row.posyandu_name}</span>
                    {/if}
                  </td>
                  <td class="py-2.5 pr-3 text-gray-600">{row.weight_kg} kg / {row.height_cm} cm / {row.lila_cm ?? "-"} cm</td>
                  <td class="py-2.5 pr-3 font-medium text-gray-800">{row.bmi ?? "-"}</td>
                  <td class="py-2.5 pr-3">
                    <span class="rounded-full border px-2 py-0.5 text-xs font-semibold {statusBadgeClass(row.nutrition_status)}">
                      {row.nutrition_status}
                    </span>
                  </td>
                  <td class="py-2.5 text-xs text-gray-600">
                    {[row.pmt_given ? "PMT" : null, row.vit_a_given ? "Vit A" : null].filter(Boolean).join(", ") || "-"}
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      </div>
    </div>
  {/if}

  <!-- Tab 4: P2P & Surveilans -->
  {#if activeTab === "p2p"}
    <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
      <form onsubmit={submitP2p} class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm space-y-4">
        <h2 class="text-base font-bold text-gray-900">Input Surveilans P2P</h2>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-name">Nama Pasien / Kasus *</label>
          <input id="p2p-name" type="text" required bind:value={p2pForm.patient_name} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Contoh: Tn. Ahmad" />
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-date">Tanggal Lapor</label>
            <input id="p2p-date" type="date" bind:value={p2pForm.report_date} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-disease">Penyakit Menular</label>
            <select id="p2p-disease" bind:value={p2pForm.disease_type} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm">
              <option value="TB">TB</option>
              <option value="DBD">DBD</option>
              <option value="Diare">Diare</option>
              <option value="ISPA">ISPA</option>
              <option value="Malaria">Malaria</option>
              <option value="Lainnya">Lainnya</option>
            </select>
          </div>
        </div>
        <div class="grid grid-cols-2 gap-3">
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-area">Desa / Kelurahan</label>
            <input id="p2p-area" type="text" bind:value={p2pForm.village_area} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="Kel. Sukamaju" />
          </div>
          <div>
            <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-status">Status Kasus</label>
            <select id="p2p-status" bind:value={p2pForm.case_status} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm">
              <option value="Suspek">Suspek</option>
              <option value="Probable">Probable</option>
              <option value="Konfirmasi">Konfirmasi</option>
              <option value="Sembuh">Sembuh</option>
              <option value="Meninggal">Meninggal</option>
            </select>
          </div>
        </div>
        <label class="flex items-center gap-2 text-sm font-semibold text-rose-700">
          <input type="checkbox" bind:checked={p2pForm.klb_status} class="rounded border-gray-300 text-rose-600" />
          Status Kejadian Luar Biasa (KLB)
        </label>
        <div>
          <label class="block text-xs font-semibold text-gray-700 mb-1" for="p2p-action">Tindak Lanjut</label>
          <input id="p2p-action" type="text" bind:value={p2pForm.action_taken} class="w-full rounded-lg border border-gray-300 px-3 py-2 text-sm" placeholder="PE, Fogging, Pelacakan Kontak..." />
        </div>
        <button type="submit" disabled={saving} class="w-full rounded-lg bg-primary-600 px-4 py-2 text-sm font-semibold text-white hover:bg-primary-700 disabled:opacity-50">
          {saving ? "Menyimpan..." : "Simpan Laporan P2P"}
        </button>
      </form>

      <div class="lg:col-span-2 rounded-xl border border-gray-200 bg-white p-5 shadow-sm overflow-x-auto">
        <h2 class="text-base font-bold text-gray-900 mb-3">Register Surveilans Penyakit Menular (P2P)</h2>
        {#if loading}
          <p class="text-sm text-gray-500">Memuat data...</p>
        {:else if p2pRecords.length === 0}
          <p class="text-sm text-gray-500">Belum ada laporan P2P.</p>
        {:else}
          <table class="w-full text-left text-sm">
            <thead class="border-b border-gray-200 text-xs uppercase text-gray-500">
              <tr>
                <th class="py-2 pr-3">Tanggal</th>
                <th class="py-2 pr-3">Nama</th>
                <th class="py-2 pr-3">Penyakit</th>
                <th class="py-2 pr-3">Wilayah</th>
                <th class="py-2 pr-3">Status</th>
                <th class="py-2">KLB</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              {#each p2pRecords as row}
                <tr>
                  <td class="py-2.5 pr-3 whitespace-nowrap text-gray-600">{row.report_date}</td>
                  <td class="py-2.5 pr-3 font-medium text-gray-900">{row.patient_name}</td>
                  <td class="py-2.5 pr-3"><span class="rounded-full bg-amber-50 px-2 py-0.5 text-xs font-semibold text-amber-800">{row.disease_type}</span></td>
                  <td class="py-2.5 pr-3 text-gray-600">{row.village_area || "-"}</td>
                  <td class="py-2.5 pr-3 text-gray-700">{row.case_status}</td>
                  <td class="py-2.5">
                    {#if row.klb_status}
                      <span class="rounded-full bg-red-100 px-2 py-0.5 text-xs font-bold text-red-700">KLB</span>
                    {:else}
                      <span class="text-xs text-gray-400">Non-KLB</span>
                    {/if}
                  </td>
                </tr>
              {/each}
            </tbody>
          </table>
        {/if}
      </div>
    </div>
  {/if}
</div>

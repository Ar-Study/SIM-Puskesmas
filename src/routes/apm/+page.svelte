<script>
  import { onMount } from 'svelte';
  import { page } from '$app/state';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser } from '$lib/auth';

  let initializing = $state(true);
  let step = $state('welcome'); // 'select_puskesmas' | 'welcome' | 'search' | 'select_poli' | 'printed'
  let puskesmasList = $state([]);
  let activePuskesmas = $state(null);
  let isLockedByUrlOrAuth = $state(false);

  let patient = $state(null);
  let clinics = $state([]);
  let selectedClinic = $state(null);
  let searchNik = $state('');
  let loading = $state(false);
  let queueNumber = $state('');
  let visitId = $state('');
  let error = $state('');
  let inactivityTimer = $state(null);

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  function resetToWelcome() {
    step = activePuskesmas ? 'welcome' : 'select_puskesmas';
    patient = null;
    selectedClinic = null;
    searchNik = '';
    queueNumber = '';
    visitId = '';
    error = '';
    resetInactivityTimer();
  }

  function resetInactivityTimer() {
    clearTimeout(inactivityTimer);
    if (!activePuskesmas) return;
    inactivityTimer = setTimeout(() => {
      resetToWelcome();
    }, 30000);
  }

  async function selectPuskesmas(key, updateUrl = false) {
    loading = true;
    error = '';
    try {
      const { data, error: rpcErr } = await supabase.rpc('apm_get_puskesmas', {
        p_key: key
      });
      if (rpcErr) throw rpcErr;
      if (!data?.puskesmas) {
        error = `Puskesmas "${key}" tidak ditemukan atau tidak aktif.`;
        return false;
      }

      activePuskesmas = data.puskesmas;
      clinics = data.clinics || [];
      step = 'welcome';

      if (updateUrl && typeof window !== 'undefined') {
        const url = new URL(window.location.href);
        url.searchParams.set('pkm', activePuskesmas.code || activePuskesmas.puskesmas_id);
        window.history.replaceState({}, '', url.toString());
      }
      return true;
    } catch (e) {
      console.error('Gagal memuat Puskesmas APM:', e);
      error = 'Gagal memuat data Puskesmas. Silakan coba lagi.';
      return false;
    } finally {
      loading = false;
    }
  }

  async function initApm() {
    initializing = true;
    error = '';
    try {
      const urlPkm =
        page.url.searchParams.get('pkm') || page.url.searchParams.get('puskesmas');

      if (urlPkm) {
        const ok = await selectPuskesmas(urlPkm, false);
        if (ok) {
          isLockedByUrlOrAuth = true;
          return;
        }
      }

      // Cek apakah perangkat sedang login sebagai user Puskesmas
      const currentUser = await getCurrentUser();
      if (currentUser?.profile?.puskesmas_id) {
        const ok = await selectPuskesmas(currentUser.profile.puskesmas_id, false);
        if (ok) {
          isLockedByUrlOrAuth = true;
          return;
        }
      }

      // Jika belum ada param & tidak login sebagai staff Puskesmas -> tampilkan daftar Puskesmas
      const { data: list, error: listErr } = await supabase.rpc('apm_list_puskesmas');
      if (listErr) throw listErr;
      puskesmasList = list || [];

      if (puskesmasList.length === 1) {
        await selectPuskesmas(puskesmasList[0].puskesmas_id, true);
      } else {
        step = 'select_puskesmas';
      }
    } catch (e) {
      console.error('Gagal inisialisasi APM:', e);
      error = 'Gagal memuat daftar Puskesmas. Silakan muat ulang halaman.';
      step = 'select_puskesmas';
    } finally {
      initializing = false;
    }
  }

  function startKiosk() {
    if (!activePuskesmas) {
      step = 'select_puskesmas';
      return;
    }
    error = '';
    step = 'search';
    resetInactivityTimer();
  }

  async function searchPatient() {
    const q = searchNik.trim();
    if (!q) {
      error = 'Masukkan NIK atau No RM';
      return;
    }
    if (!activePuskesmas) {
      error = 'Puskesmas belum dipilih.';
      return;
    }

    loading = true;
    error = '';
    resetInactivityTimer();

    try {
      const { data, error: rpcErr } = await supabase.rpc('apm_find_patient', {
        p_puskesmas_id: activePuskesmas.puskesmas_id,
        p_identifier: q
      });

      if (rpcErr) throw rpcErr;

      if (!data) {
        error = `Pasien tidak ditemukan di ${activePuskesmas.name}. Pastikan NIK/No RM sudah terdaftar atau hubungi loket registrasi.`;
        return;
      }

      patient = data;
      step = 'select_poli';
    } catch (e) {
      console.error('Cari pasien APM error:', e);
      error = 'Terjadi kesalahan saat mencari data pasien. Silakan coba lagi.';
    } finally {
      loading = false;
    }
  }

  async function confirmQueue() {
    if (!selectedClinic || !patient || !activePuskesmas) return;
    loading = true;
    error = '';
    resetInactivityTimer();

    try {
      const today = getLocalDateString();
      const { data, error: rpcErr } = await supabase.rpc('apm_register_queue', {
        p_puskesmas_id: activePuskesmas.puskesmas_id,
        p_patient_id: patient.patient_id,
        p_clinic_id: selectedClinic.clinic_id,
        p_queue_date: today
      });

      if (rpcErr) throw rpcErr;

      queueNumber = data.queue_number;
      visitId = data.visit_id;
      step = 'printed';
      setTimeout(resetToWelcome, 15000);
    } catch (e) {
      console.error('Gagal membuat antrian:', e);
      error = 'Gagal membuat nomor antrian: ' + (e.message || 'Silakan hubungi petugas.');
    } finally {
      loading = false;
    }
  }

  function switchPuskesmas() {
    activePuskesmas = null;
    clinics = [];
    patient = null;
    selectedClinic = null;
    error = '';
    step = 'select_puskesmas';
    if (puskesmasList.length === 0) {
      supabase.rpc('apm_list_puskesmas').then(({ data }) => {
        puskesmasList = data || [];
      });
    }
  }

  function handleKeydown() {
    resetInactivityTimer();
  }

  onMount(() => {
    initApm();
    return () => clearTimeout(inactivityTimer);
  });
</script>

<svelte:head>
  <title>APM - {activePuskesmas?.name || 'Antrian Mandiri'} - SMARTHEALTH</title>
</svelte:head>

<div
  class="min-h-screen bg-gradient-to-br from-emerald-600 via-emerald-700 to-emerald-900 flex items-center justify-center select-none py-10"
  onmousemove={handleKeydown}
  onkeydown={handleKeydown}
  ontouchstart={handleKeydown}
>
  {#if initializing}
    <div class="text-center space-y-4">
      <div class="w-14 h-14 mx-auto border-4 border-white/30 border-t-white rounded-full animate-spin"></div>
      <p class="text-white/90 text-lg font-medium">Memuat Anjungan Pendaftaran Mandiri...</p>
    </div>

  {:else if step === 'select_puskesmas'}
    <div class="w-full max-w-2xl space-y-6 px-6">
      <div class="text-center">
        <div class="inline-flex items-center gap-2 px-4 py-1.5 rounded-full bg-white/15 text-emerald-100 text-sm font-medium mb-4 border border-white/20">
          Anjungan Pendaftaran Mandiri (APM)
        </div>
        <h1 class="text-4xl font-bold text-white mb-2">Pilih Puskesmas</h1>
        <p class="text-lg text-emerald-100">Pilih lokasi Puskesmas tujuan Anda untuk mengambil nomor antrian</p>
      </div>

      <div class="bg-white rounded-3xl shadow-2xl p-6 sm:p-8 space-y-4">
        {#if error}
          <div class="p-4 bg-red-50 border border-red-200 rounded-xl text-red-700 text-center text-sm">{error}</div>
        {/if}

        {#if puskesmasList.length === 0}
          <p class="text-center text-gray-500 py-8">Belum ada Puskesmas aktif yang tersedia.</p>
        {:else}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            {#each puskesmasList as pkm}
              <button
                onclick={() => selectPuskesmas(pkm.puskesmas_id, true)}
                disabled={loading}
                class="p-5 rounded-2xl border-2 border-gray-200 hover:border-emerald-500 hover:bg-emerald-50 text-left transition-all duration-200 active:scale-[0.98]"
              >
                <div class="flex items-center justify-between gap-2">
                  <p class="text-lg font-bold text-gray-900">{pkm.name}</p>
                  {#if pkm.code}
                    <span class="font-mono text-xs px-2 py-0.5 rounded bg-emerald-100 text-emerald-700 font-semibold">{pkm.code}</span>
                  {/if}
                </div>
                <p class="text-sm text-gray-500 mt-1">
                  {[pkm.address, pkm.district, pkm.city].filter(Boolean).join(', ') || 'Puskesmas Digital SMARTHEALTH'}
                </p>
              </button>
            {/each}
          </div>
        {/if}
      </div>
    </div>

  {:else if step === 'welcome'}
    <div class="text-center space-y-8 px-8 max-w-2xl">
      <div class="w-32 h-32 mx-auto bg-white/15 backdrop-blur-sm rounded-3xl flex items-center justify-center border border-white/20 shadow-2xl">
        <svg class="w-20 h-20 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.5">
          <path stroke-linecap="round" stroke-linejoin="round" d="M4.26 10.147a60.438 60.438 0 0 0-.491 6.347A48.62 48.62 0 0 1 12 20.904a48.62 48.62 0 0 1 8.232-4.41 60.46 60.46 0 0 0-.491-6.347m-15.482 0a50.636 50.636 0 0 0-2.658-.813A59.906 59.906 0 0 1 12 3.493a59.903 59.903 0 0 1 10.399 5.84c-.896.248-1.783.52-2.658.814m-15.482 0A50.717 50.717 0 0 1 12 13.489a50.702 50.702 0 0 1 7.74-3.342" />
        </svg>
      </div>
      <div>
        <p class="text-sm uppercase tracking-widest text-emerald-200 font-semibold mb-2">SMARTHEALTH • ANJUNGAN MANDIRI</p>
        <h1 class="text-4xl sm:text-6xl font-bold text-white mb-3 tracking-tight">{activePuskesmas?.name}</h1>
        {#if activePuskesmas?.address || activePuskesmas?.city}
          <p class="text-lg sm:text-xl text-emerald-100/90 font-medium">
            {[activePuskesmas.address, activePuskesmas.district, activePuskesmas.city].filter(Boolean).join(', ')}
          </p>
        {/if}
      </div>
      <button
        onclick={startKiosk}
        class="px-14 py-7 bg-white text-emerald-700 text-2xl sm:text-3xl font-bold rounded-3xl shadow-2xl hover:bg-emerald-50 active:scale-95 transition-all duration-200"
      >
        Ambil Nomor Antrian
      </button>
      <p class="text-emerald-200/70 text-base">Sentuh tombol di atas untuk mendaftar tanpa login</p>
    </div>

  {:else if step === 'search'}
    <div class="w-full max-w-xl space-y-8 px-6">
      <div class="text-center">
        <span class="inline-block px-3 py-1 rounded-full bg-white/15 text-emerald-100 text-sm font-semibold mb-3">
          {activePuskesmas?.name}
        </span>
        <h2 class="text-4xl font-bold text-white mb-2">Identifikasi Diri</h2>
        <p class="text-xl text-emerald-100">Masukkan NIK atau No RM Anda</p>
      </div>

      <div class="bg-white rounded-3xl shadow-2xl p-8 space-y-6">
        {#if error}
          <div class="p-4 bg-red-50 border border-red-200 rounded-xl text-red-700 text-center text-base">{error}</div>
        {/if}

        <input
          type="text"
          bind:value={searchNik}
          onkeydown={(e) => { if (e.key === 'Enter') searchPatient(); }}
          placeholder="NIK atau No RM"
          class="w-full px-6 py-5 text-2xl text-center rounded-xl border-2 border-gray-300 focus:border-emerald-500 focus:ring-4 focus:ring-emerald-100 outline-none transition-all"
          autofocus
        />

        <div class="flex gap-4">
          <button onclick={resetToWelcome} class="flex-1 py-5 text-xl font-semibold bg-gray-100 text-gray-700 rounded-xl hover:bg-gray-200 active:scale-95 transition-all">
            Kembali
          </button>
          <button onclick={searchPatient} disabled={loading || !searchNik.trim()} class="flex-1 py-5 text-xl font-semibold bg-emerald-600 text-white rounded-xl hover:bg-emerald-700 active:scale-95 transition-all disabled:opacity-50">
            {loading ? 'Mencari...' : 'Cari'}
          </button>
        </div>
      </div>
    </div>

  {:else if step === 'select_poli'}
    <div class="w-full max-w-2xl space-y-8 px-6">
      <div class="text-center">
        <span class="inline-block px-3 py-1 rounded-full bg-white/15 text-emerald-100 text-sm font-semibold mb-2">
          {activePuskesmas?.name}
        </span>
        <p class="text-xl text-emerald-100 mb-1">Halo, <span class="font-bold text-white">{patient?.full_name}</span> ({patient?.no_rm})</p>
        <h2 class="text-4xl font-bold text-white mb-2">Pilih Poli</h2>
        <p class="text-xl text-emerald-100">Pilih poli yang ingin Anda kunjungi</p>
      </div>

      <div class="bg-white rounded-3xl shadow-2xl p-8">
        {#if error}
          <div class="mb-6 p-4 bg-red-50 border border-red-200 rounded-xl text-red-700 text-center text-base">{error}</div>
        {/if}

        {#if clinics.length === 0}
          <p class="text-center text-gray-500 text-xl py-8">Belum ada poli aktif di Puskesmas ini.</p>
        {:else}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            {#each clinics as clinic}
              <button
                onclick={() => { selectedClinic = clinic; resetInactivityTimer(); }}
                class="p-5 rounded-2xl border-2 text-left transition-all duration-200
                  {selectedClinic?.clinic_id === clinic.clinic_id
                    ? 'border-emerald-500 bg-emerald-50 ring-4 ring-emerald-100'
                    : 'border-gray-200 hover:border-emerald-300 hover:bg-gray-50'}"
              >
                <p class="text-xl font-bold text-gray-900">{clinic.name}</p>
                <p class="text-sm text-gray-500 mt-1">{clinic.description || 'Pelayanan umum'}</p>
              </button>
            {/each}
          </div>
        {/if}

        <div class="flex gap-4 mt-8">
          <button onclick={() => { step = 'search'; error = ''; }} class="flex-1 py-4 text-lg font-semibold bg-gray-100 text-gray-700 rounded-xl hover:bg-gray-200 active:scale-95 transition-all">
            Kembali
          </button>
          <button onclick={confirmQueue} disabled={!selectedClinic || loading} class="flex-1 py-4 text-lg font-semibold bg-emerald-600 text-white rounded-xl hover:bg-emerald-700 active:scale-95 transition-all disabled:opacity-50">
            {loading ? 'Memproses...' : 'Konfirmasi'}
          </button>
        </div>
      </div>
    </div>

  {:else if step === 'printed'}
    <div class="text-center space-y-6 px-8">
      <div class="w-24 h-24 mx-auto bg-white/15 rounded-full flex items-center justify-center">
        <svg class="w-14 h-14 text-white" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
          <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
        </svg>
      </div>
      <div>
        <p class="text-lg font-semibold text-emerald-200 mb-2">{activePuskesmas?.name}</p>
        <h2 class="text-4xl sm:text-5xl font-bold text-white mb-4">Nomor Antrian Anda</h2>
        <div class="text-6xl sm:text-8xl font-black text-white tracking-wider bg-white/10 inline-block px-10 py-6 rounded-3xl">
          {queueNumber}
        </div>
        {#if visitId}
          <p class="text-lg font-mono text-emerald-100 mt-4">ID Kunjungan: <span class="font-bold text-white">{visitId}</span></p>
        {/if}
        <p class="text-2xl text-emerald-100 mt-4">{selectedClinic?.name}</p>
        <p class="text-lg text-emerald-200/70 mt-2">Silakan menunggu di area tunggu poli</p>
      </div>
      <button
        onclick={resetToWelcome}
        class="px-8 py-3 bg-white/15 text-white font-semibold rounded-xl hover:bg-white/25 transition-colors"
      >
        Selesai
      </button>
    </div>
  {/if}

  <div class="fixed top-5 right-5 flex items-center gap-2">
    {#if !isLockedByUrlOrAuth && activePuskesmas && step === 'welcome' && puskesmasList.length > 1}
      <button
        onclick={switchPuskesmas}
        class="px-4 py-2 bg-white/10 text-white rounded-lg hover:bg-white/20 transition-colors text-sm"
      >
        Ganti Puskesmas
      </button>
    {/if}
    {#if step !== 'welcome' && step !== 'select_puskesmas' && step !== 'printed'}
      <button
        onclick={resetToWelcome}
        class="px-4 py-2 bg-white/10 text-white rounded-lg hover:bg-white/20 transition-colors text-sm"
      >
        Beranda
      </button>
    {/if}
  </div>
</div>

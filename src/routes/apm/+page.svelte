<script>
  import { onMount } from 'svelte';
  import { page } from '$app/state';
  import { jsPDF } from 'jspdf';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser } from '$lib/auth';
  import { splitQueueNumber, formatDateTime, filterClinicalPolis } from '$lib/utils/helpers';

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
  let registeredAt = $state(null);
  let error = $state('');
  let inactivityTimer = $state(null);

  const queueParts = $derived(splitQueueNumber(queueNumber));

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  function resetToWelcome() {
    clearTimeout(inactivityTimer);
    step = activePuskesmas ? 'welcome' : 'select_puskesmas';
    patient = null;
    selectedClinic = null;
    searchNik = '';
    queueNumber = '';
    visitId = '';
    registeredAt = null;
    error = '';
  }

  function resetInactivityTimer() {
    clearTimeout(inactivityTimer);
    if (!activePuskesmas || step === 'printed' || step === 'welcome' || step === 'select_puskesmas') return;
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
      clinics = filterClinicalPolis(data.clinics || [], { includeIgd: false });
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
      registeredAt = new Date().toISOString();
      clearTimeout(inactivityTimer);
      step = 'printed';
    } catch (e) {
      console.error('Gagal membuat antrian:', e);
      error = 'Gagal membuat nomor antrian: ' + (e.message || 'Silakan hubungi petugas.');
    } finally {
      loading = false;
    }
  }

  function downloadTicketImage() {
    if (!queueNumber) return;
    const canvas = document.createElement('canvas');
    const w = 720;
    const h = 920;
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');

    ctx.fillStyle = '#f8fafc';
    ctx.fillRect(0, 0, w, h);

    // Header band
    ctx.fillStyle = '#059669';
    ctx.fillRect(0, 0, w, 175);

    ctx.fillStyle = '#a7f3d0';
    ctx.font = 'bold 20px sans-serif';
    ctx.textAlign = 'center';
    ctx.fillText('SMARTHEALTH • NOMOR ANTRIAN APM', w / 2, 54);

    ctx.fillStyle = '#ffffff';
    ctx.font = 'bold 34px sans-serif';
    ctx.fillText(activePuskesmas?.name || 'Puskesmas', w / 2, 108);

    const addr = [activePuskesmas?.address, activePuskesmas?.city].filter(Boolean).join(', ');
    if (addr) {
      ctx.fillStyle = '#d1fae5';
      ctx.font = '18px sans-serif';
      ctx.fillText(addr.slice(0, 56), w / 2, 144);
    }

    // Main card
    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#e2e8f0';
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.roundRect(40, 205, w - 80, 665, 24);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#64748b';
    ctx.font = 'bold 22px sans-serif';
    ctx.fillText('NOMOR ANTRIAN ANDA', w / 2, 265);

    const parts = splitQueueNumber(queueNumber);
    if (parts.prefix) {
      ctx.fillStyle = '#94a3b8';
      ctx.font = 'bold 30px monospace';
      ctx.fillText(parts.prefix, w / 2, 325);
    }

    ctx.fillStyle = '#047857';
    ctx.font = '900 170px sans-serif';
    ctx.fillText(parts.shortNumber, w / 2, 495);

    ctx.fillStyle = '#0f172a';
    ctx.font = 'bold 32px sans-serif';
    ctx.fillText(selectedClinic?.name || '-', w / 2, 565);

    // Divider
    ctx.strokeStyle = '#cbd5e1';
    ctx.setLineDash([8, 8]);
    ctx.beginPath();
    ctx.moveTo(80, 605);
    ctx.lineTo(w - 80, 605);
    ctx.stroke();
    ctx.setLineDash([]);

    // Details
    ctx.textAlign = 'left';
    const rows = [
      ['ID Kunjungan', visitId || '-'],
      ['Nama Pasien', patient?.full_name || '-'],
      ['No. RM', patient?.no_rm || '-'],
      ['Waktu Daftar', formatDateTime(registeredAt)]
    ];
    let y = 660;
    for (const [label, val] of rows) {
      ctx.fillStyle = '#64748b';
      ctx.font = '20px sans-serif';
      ctx.textAlign = 'left';
      ctx.fillText(label, 80, y);

      ctx.fillStyle = '#0f172a';
      ctx.font = 'bold 22px monospace';
      ctx.textAlign = 'right';
      ctx.fillText(String(val), w - 80, y);
      y += 48;
    }

    ctx.textAlign = 'center';
    ctx.fillStyle = '#64748b';
    ctx.font = '18px sans-serif';
    ctx.fillText('Silakan menunggu di area tunggu poli', w / 2, 845);

    const link = document.createElement('a');
    link.download = `antrian-${queueNumber}.png`;
    link.href = canvas.toDataURL('image/png');
    link.click();
  }

  function downloadTicketPdf() {
    if (!queueNumber) return;
    const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: [105, 148] });
    const w = 105;
    const parts = splitQueueNumber(queueNumber);

    doc.setFillColor(5, 150, 105);
    doc.rect(0, 0, w, 28, 'F');

    doc.setTextColor(209, 250, 229);
    doc.setFontSize(8);
    doc.setFont('helvetica', 'bold');
    doc.text('SMARTHEALTH • ANJUNGAN MANDIRI', w / 2, 9, { align: 'center' });

    doc.setTextColor(255, 255, 255);
    doc.setFontSize(13);
    doc.text(activePuskesmas?.name || 'Puskesmas', w / 2, 17, { align: 'center' });

    const addr = [activePuskesmas?.address, activePuskesmas?.city].filter(Boolean).join(', ');
    if (addr) {
      doc.setFontSize(7);
      doc.setFont('helvetica', 'normal');
      doc.text(addr.slice(0, 55), w / 2, 23, { align: 'center' });
    }

    doc.setTextColor(100, 116, 139);
    doc.setFontSize(9);
    doc.setFont('helvetica', 'bold');
    doc.text('NOMOR ANTRIAN ANDA', w / 2, 40, { align: 'center' });

    if (parts.prefix) {
      doc.setTextColor(148, 163, 184);
      doc.setFontSize(11);
      doc.setFont('courier', 'bold');
      doc.text(parts.prefix, w / 2, 48, { align: 'center' });
    }

    doc.setTextColor(4, 120, 87);
    doc.setFontSize(46);
    doc.setFont('helvetica', 'bold');
    doc.text(parts.shortNumber, w / 2, 68, { align: 'center' });

    doc.setTextColor(15, 23, 42);
    doc.setFontSize(13);
    doc.text(selectedClinic?.name || '-', w / 2, 80, { align: 'center' });

    doc.setDrawColor(203, 213, 225);
    doc.line(10, 86, w - 10, 86);

    const rows = [
      ['ID Kunjungan', visitId || '-'],
      ['Pasien', patient?.full_name || '-'],
      ['No. RM', patient?.no_rm || '-'],
      ['Waktu', formatDateTime(registeredAt)]
    ];
    let y = 95;
    for (const [label, val] of rows) {
      doc.setTextColor(100, 116, 139);
      doc.setFontSize(8);
      doc.setFont('helvetica', 'normal');
      doc.text(label, 12, y);

      doc.setTextColor(15, 23, 42);
      doc.setFontSize(8.5);
      doc.setFont('courier', 'bold');
      doc.text(String(val), w - 12, y, { align: 'right' });
      y += 8;
    }

    doc.setTextColor(100, 116, 139);
    doc.setFontSize(7.5);
    doc.setFont('helvetica', 'normal');
    doc.text('Silakan menunggu di area tunggu poli', w / 2, 136, { align: 'center' });

    doc.save(`antrian-${queueNumber}.pdf`);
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

  function handlePrintTicket() {
    resetInactivityTimer();
    printQueueTicket({
      queue_number: queueNumber,
      patient_name: patient?.full_name || '-',
      no_rm: patient?.no_rm || '-',
      clinic_name: selectedClinic?.name || '-',
      queue_date: getLocalDateString(),
      puskesmas_name: activePuskesmas?.name || '',
      visit_id: visitId
    });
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
    <div class="w-full max-w-md px-6">
      <div class="bg-white rounded-3xl shadow-2xl overflow-hidden text-center">
        <div class="bg-emerald-700 px-6 py-5 text-white">
          <p class="text-xs uppercase tracking-widest text-emerald-200 font-semibold">SMARTHEALTH • ANJUNGAN MANDIRI</p>
          <p class="text-xl font-bold mt-1">{activePuskesmas?.name}</p>
        </div>

        <div class="px-6 py-7 space-y-5">
          <div>
            <p class="text-xs font-semibold uppercase tracking-wider text-gray-400">Nomor Antrian Anda</p>
            <div class="mt-2 inline-flex flex-col items-center px-8 py-4 rounded-2xl bg-emerald-50 border-2 border-emerald-200">
              {#if queueParts.prefix}
                <span class="text-sm font-mono font-semibold text-emerald-600/80 tracking-widest">
                  {queueParts.prefix}
                </span>
              {/if}
              <span class="text-7xl sm:text-8xl font-black text-emerald-700 tracking-wider leading-none mt-1">
                {queueParts.shortNumber}
              </span>
            </div>
            <p class="text-xl font-bold text-gray-900 mt-4">{selectedClinic?.name}</p>
          </div>

          <div class="border-t border-dashed border-gray-200 pt-4 space-y-2 text-sm">
            {#if visitId}
              <div class="flex justify-between items-center">
                <span class="text-gray-500">ID Kunjungan</span>
                <span class="font-mono font-bold text-gray-900">{visitId}</span>
              </div>
            {/if}
            <div class="flex justify-between items-center">
              <span class="text-gray-500">Pasien</span>
              <span class="font-semibold text-gray-900">{patient?.full_name || '-'}</span>
            </div>
            <div class="flex justify-between items-center">
              <span class="text-gray-500">No. RM</span>
              <span class="font-mono text-gray-700">{patient?.no_rm || '-'}</span>
            </div>
            <div class="flex justify-between items-center">
              <span class="text-gray-500">Waktu</span>
              <span class="text-gray-700 text-xs">{formatDateTime(registeredAt)}</span>
            </div>
          </div>

          <p class="text-xs text-gray-400">Silakan download nomor antrian ini &amp; menunggu di area tunggu poli</p>

          <div class="grid grid-cols-2 gap-3 pt-1">
            <button
              type="button"
              onclick={downloadTicketImage}
              class="py-3 px-4 rounded-xl bg-emerald-600 text-white text-sm font-semibold hover:bg-emerald-700 active:scale-95 transition-all flex items-center justify-center gap-2"
            >
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 005.25 21h13.5A2.25 2.25 0 0021 18.75V16.5M16.5 12L12 16.5m0 0L7.5 12m4.5 4.5V3" />
              </svg>
              Download Gambar
            </button>
            <button
              type="button"
              onclick={downloadTicketPdf}
              class="py-3 px-4 rounded-xl bg-slate-800 text-white text-sm font-semibold hover:bg-slate-900 active:scale-95 transition-all flex items-center justify-center gap-2"
            >
              <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 00-3.375-3.375h-1.5A1.125 1.125 0 0113.5 7.125v-1.5a3.375 3.375 0 00-3.375-3.375H8.25m2.25 0H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 00-9-9z" />
              </svg>
              Download PDF
            </button>
          </div>

          <button
            type="button"
            onclick={resetToWelcome}
            class="w-full py-3 rounded-xl bg-gray-100 text-gray-700 text-sm font-semibold hover:bg-gray-200 transition-colors"
          >
            Selesai
          </button>
        </div>
      </div>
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

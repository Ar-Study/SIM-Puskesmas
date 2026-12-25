<script>
  import { onMount } from 'svelte';
  import { page } from '$app/state';
  import { supabase } from '$lib/supabase';
  import { getCurrentUser } from '$lib/auth';
  import {
    formatQueueSpeechText,
    speakQueueCall,
    getSoundPreference,
    setSoundPreference
  } from '$lib/utils/queueService';

  let initializing = $state(true);
  let loadingQueue = $state(false);
  let error = $state('');
  let migrationNotice = $state('');

  let puskesmasList = $state([]);
  let activePuskesmas = $state(null);
  let clinics = $state([]);
  let queueItems = $state([]);

  let soundEnabled = $state(true);
  let isFullscreen = $state(false);
  let realtimeStatus = $state('CONNECTING');
  let isFlashing = $state(false);

  let now = $state(new Date());

  let realtimeChannel = null;
  let clockInterval = null;
  let pollInterval = null;
  let flashTimeout = null;
  let lastSpokenKey = '';

  function getLocalDateString(date = new Date()) {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  function formatTimeWIB(date) {
    return new Intl.DateTimeFormat('id-ID', {
      timeZone: 'Asia/Jakarta',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hour12: false
    }).format(date);
  }

  function formatDateWIB(date) {
    return new Intl.DateTimeFormat('id-ID', {
      timeZone: 'Asia/Jakarta',
      weekday: 'long',
      day: 'numeric',
      month: 'long',
      year: 'numeric'
    }).format(date);
  }

  function formatCalledTime(isoString) {
    if (!isoString) return '';
    try {
      return (
        new Intl.DateTimeFormat('id-ID', {
          timeZone: 'Asia/Jakarta',
          hour: '2-digit',
          minute: '2-digit',
          hour12: false
        }).format(new Date(isoString)) + ' WIB'
      );
    } catch {
      return '';
    }
  }

  function triggerFlash() {
    clearTimeout(flashTimeout);
    isFlashing = true;
    flashTimeout = setTimeout(() => {
      isFlashing = false;
    }, 3500);
  }

  function announceItem(item) {
    if (!item || !item.queue_number) return;
    const key = `${item.id}:${item.called_at || ''}:${item.call_times || 0}`;
    if (key === lastSpokenKey) return;
    lastSpokenKey = key;

    triggerFlash();

    if (soundEnabled) {
      const text = formatQueueSpeechText(
        item.queue_number,
        item.patient_name,
        item.clinic_name
      );
      speakQueueCall(text, { enabled: true });
    }
  }

  function toggleSound() {
    const next = !soundEnabled;
    soundEnabled = setSoundPreference(next);

    if (soundEnabled) {
      if (activeCall) {
        const text = formatQueueSpeechText(
          activeCall.queue_number,
          activeCall.patient_name,
          activeCall.clinic_name
        );
        speakQueueCall(text, { enabled: true });
      } else {
        speakQueueCall('Suara panggilan antrian aktif', { enabled: true });
      }
    } else if (typeof window !== 'undefined' && window.speechSynthesis) {
      window.speechSynthesis.cancel();
    }
  }

  async function toggleFullscreen() {
    if (typeof document === 'undefined') return;
    try {
      if (!document.fullscreenElement) {
        await document.documentElement.requestFullscreen();
      } else {
        await document.exitFullscreen();
      }
    } catch (e) {
      console.warn('Fullscreen toggle gagal:', e);
    }
  }

  async function fetchQueueFallback(puskesmasId, today) {
    const { data, error: queryErr } = await supabase
      .from('queue_numbers')
      .select(
        'id, queue_number, status, called_at, created_at, clinic_id, clinics(name), patients(full_name), patient_visitations(call_times)'
      )
      .eq('puskesmas_id', puskesmasId)
      .eq('queue_date', today)
      .order('called_at', { ascending: false, nullsFirst: false })
      .order('created_at', { ascending: true });

    if (queryErr) throw queryErr;

    return (data || []).map((row) => ({
      id: row.id,
      queue_number: row.queue_number,
      status: row.status,
      called_at: row.called_at,
      created_at: row.created_at,
      clinic_id: row.clinic_id,
      clinic_name: row.clinics?.name || 'Poli Umum',
      patient_name: row.patients?.full_name || '',
      call_times: row.patient_visitations?.call_times || 0
    }));
  }

  async function loadQueueDisplay(announcedId = null) {
    if (!activePuskesmas?.puskesmas_id) return;
    loadingQueue = true;
    try {
      const today = getLocalDateString();
      const { data, error: rpcErr } = await supabase.rpc('get_public_queue_display', {
        p_puskesmas_id: activePuskesmas.puskesmas_id,
        p_queue_date: today
      });

      if (rpcErr) {
        const isMissingRpc =
          rpcErr.code === 'PGRST202' ||
          String(rpcErr.message || '').includes('get_public_queue_display');

        if (isMissingRpc) {
          const fallbackRows = await fetchQueueFallback(activePuskesmas.puskesmas_id, today);
          queueItems = fallbackRows;
          error = '';
          migrationNotice =
            'Mode fallback aktif: jalankan migrasi 011_queue_calling_realtime.sql di Supabase SQL Editor agar layar TV publik bisa diakses tanpa login.';
        } else {
          throw rpcErr;
        }
      } else {
        queueItems = Array.isArray(data) ? data : [];
        error = '';
        migrationNotice = '';
      }

      if (announcedId !== null) {
        const target = queueItems.find((item) => item.id === announcedId);
        if (target && target.status === 'called') {
          announceItem(target);
        }
      }
    } catch (e) {
      console.error('Gagal memuat antrian publik:', e);
      error = 'Gagal memuat data antrian. Pastikan migrasi 011_queue_calling_realtime.sql sudah dijalankan di Supabase.';
    } finally {
      loadingQueue = false;
    }
  }

  function cleanupRealtime() {
    if (realtimeChannel) {
      supabase.removeChannel(realtimeChannel);
      realtimeChannel = null;
    }
  }

  function subscribeRealtime(puskesmasId) {
    cleanupRealtime();
    if (!puskesmasId) return;

    realtimeStatus = 'CONNECTING';
    realtimeChannel = supabase
      .channel(`public-queue-display-${puskesmasId}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'queue_numbers',
          filter: `puskesmas_id=eq.${puskesmasId}`
        },
        async (payload) => {
          const nextRow = payload.new;
          const prevRow = payload.old;
          const isCallOrRecall =
            nextRow &&
            nextRow.status === 'called' &&
            (payload.eventType === 'INSERT' ||
              prevRow?.status !== 'called' ||
              nextRow.called_at !== prevRow?.called_at);

          await loadQueueDisplay(isCallOrRecall ? nextRow.id : null);
        }
      )
      .subscribe((status) => {
        realtimeStatus = status;
      });
  }

  async function selectPuskesmas(key, updateUrl = false) {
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
      lastSpokenKey = '';

      if (updateUrl && typeof window !== 'undefined') {
        const url = new URL(window.location.href);
        url.searchParams.set('puskesmas', activePuskesmas.puskesmas_id);
        url.searchParams.delete('pkm');
        window.history.replaceState({}, '', url.toString());
      }

      await loadQueueDisplay();
      subscribeRealtime(activePuskesmas.puskesmas_id);
      return true;
    } catch (e) {
      console.error('Gagal memuat Puskesmas:', e);
      error = 'Gagal memuat data Puskesmas. Silakan coba lagi.';
      return false;
    }
  }

  async function initDisplay() {
    initializing = true;
    error = '';
    try {
      const { data: list, error: listErr } = await supabase.rpc('apm_list_puskesmas');
      if (!listErr && Array.isArray(list)) {
        puskesmasList = list;
      }

      const urlPkm =
        page.url.searchParams.get('puskesmas') || page.url.searchParams.get('pkm');

      if (urlPkm) {
        const ok = await selectPuskesmas(urlPkm, false);
        if (ok) return;
      }

      const currentUser = await getCurrentUser();
      if (currentUser?.profile?.puskesmas_id) {
        const ok = await selectPuskesmas(currentUser.profile.puskesmas_id, false);
        if (ok) return;
      }

      if (puskesmasList.length === 1) {
        await selectPuskesmas(puskesmasList[0].puskesmas_id, true);
      }
    } catch (e) {
      console.error('Gagal inisialisasi layar antrian:', e);
      error = 'Gagal memuat layar antrian. Silakan muat ulang halaman.';
    } finally {
      initializing = false;
    }
  }

  const calledItems = $derived(
    queueItems
      .filter((item) => item.status === 'called')
      .sort((a, b) => {
        const ta = a.called_at ? new Date(a.called_at).getTime() : 0;
        const tb = b.called_at ? new Date(b.called_at).getTime() : 0;
        return tb - ta;
      })
  );

  const activeCall = $derived(calledItems[0] || null);

  const totalWaiting = $derived(
    queueItems.filter((item) => item.status === 'waiting').length
  );

  const totalCompleted = $derived(
    queueItems.filter((item) => item.status === 'completed').length
  );

  const clinicCards = $derived.by(() => {
    const map = new Map();

    for (const c of clinics) {
      map.set(c.clinic_id, {
        clinic_id: c.clinic_id,
        name: c.name,
        called: null,
        waiting: []
      });
    }

    for (const item of queueItems) {
      const cid = item.clinic_id || 'unknown';
      if (!map.has(cid)) {
        map.set(cid, {
          clinic_id: cid,
          name: item.clinic_name || 'Poli Umum',
          called: null,
          waiting: []
        });
      }
      const entry = map.get(cid);
      if (item.status === 'called') {
        if (
          !entry.called ||
          new Date(item.called_at || 0).getTime() >
            new Date(entry.called.called_at || 0).getTime()
        ) {
          entry.called = item;
        }
      } else if (item.status === 'waiting') {
        entry.waiting.push(item);
      }
    }

    for (const entry of map.values()) {
      entry.waiting.sort(
        (a, b) =>
          new Date(a.created_at || 0).getTime() -
          new Date(b.created_at || 0).getTime()
      );
    }

    return Array.from(map.values());
  });

  onMount(() => {
    soundEnabled = getSoundPreference();
    initDisplay();

    clockInterval = setInterval(() => {
      now = new Date();
    }, 1000);

    pollInterval = setInterval(() => {
      if (activePuskesmas?.puskesmas_id) {
        loadQueueDisplay();
      }
    }, 30000);

    const handleFullscreenChange = () => {
      isFullscreen = Boolean(document.fullscreenElement);
    };
    document.addEventListener('fullscreenchange', handleFullscreenChange);

    return () => {
      clearInterval(clockInterval);
      clearInterval(pollInterval);
      clearTimeout(flashTimeout);
      cleanupRealtime();
      document.removeEventListener('fullscreenchange', handleFullscreenChange);
    };
  });
</script>

<svelte:head>
  <title>Layar Antrian - {activePuskesmas?.name || 'SMARTHEALTH'}</title>
</svelte:head>

<div
  class="min-h-screen bg-gradient-to-br from-emerald-50/80 via-slate-50 to-teal-50/60 text-slate-900 flex flex-col select-none"
>
  {#if initializing}
    <div class="flex-1 flex flex-col items-center justify-center gap-4 p-8">
      <div
        class="w-14 h-14 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"
      ></div>
      <p class="text-slate-600 text-lg font-medium">Memuat Layar Antrian...</p>
    </div>
  {:else if !activePuskesmas}
    <div class="flex-1 flex items-center justify-center p-6">
      <div class="w-full max-w-2xl space-y-6">
        <div class="text-center space-y-2">
          <div
            class="inline-flex items-center gap-2 px-4 py-1.5 rounded-full bg-emerald-100 text-emerald-700 text-xs font-bold tracking-wider border border-emerald-200"
          >
            SMARTHEALTH • LAYAR ANTRIAN TV
          </div>
          <h1 class="text-3xl sm:text-4xl font-extrabold text-slate-900">Pilih Puskesmas</h1>
          <p class="text-slate-500 text-base sm:text-lg">
            Pilih Puskesmas untuk menampilkan layar panggilan antrian ruang tunggu
          </p>
        </div>

        {#if error}
          <div
            class="p-4 rounded-2xl bg-red-50 border border-red-200 text-red-700 text-sm text-center font-medium"
          >
            {error}
          </div>
        {/if}

        {#if puskesmasList.length === 0}
          <div
            class="p-10 rounded-2xl bg-white border border-slate-200 shadow-sm text-center text-slate-500"
          >
            Belum ada Puskesmas aktif yang tersedia.
          </div>
        {:else}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            {#each puskesmasList as pkm}
              <button
                onclick={() => selectPuskesmas(pkm.puskesmas_id, true)}
                class="p-6 rounded-2xl bg-white border-2 border-slate-200 hover:border-emerald-500 hover:shadow-md text-left transition-all"
              >
                <div class="flex items-center justify-between gap-2">
                  <p class="text-lg font-bold text-slate-900">{pkm.name}</p>
                  {#if pkm.code}
                    <span
                      class="font-mono text-xs px-2.5 py-1 rounded-lg bg-emerald-50 text-emerald-700 border border-emerald-200 font-semibold"
                    >
                      {pkm.code}
                    </span>
                  {/if}
                </div>
                <p class="text-sm text-slate-500 mt-1.5">
                  {[pkm.address, pkm.district, pkm.city].filter(Boolean).join(', ') ||
                    'Puskesmas Digital SMARTHEALTH'}
                </p>
              </button>
            {/each}
          </div>
        {/if}
      </div>
    </div>
  {:else}
    <!-- Bright Medical Top Header -->
    <header
      class="bg-white/95 backdrop-blur-md border-b border-slate-200/80 px-4 sm:px-6 lg:px-8 py-3.5 sticky top-0 z-20 shadow-sm"
    >
      <div class="max-w-[1800px] mx-auto flex flex-wrap items-center justify-between gap-3 sm:gap-4">
        <div class="flex items-center gap-3.5 min-w-0">
          <div
            class="w-11 h-11 sm:w-12 sm:h-12 rounded-2xl bg-gradient-to-br from-emerald-500 to-teal-600 flex items-center justify-center flex-shrink-0 shadow-md shadow-emerald-500/20"
          >
            <svg
              class="w-6 h-6 sm:w-7 sm:h-7 text-white"
              fill="none"
              viewBox="0 0 24 24"
              stroke="currentColor"
              stroke-width="2"
            >
              <path
                stroke-linecap="round"
                stroke-linejoin="round"
                d="M4.26 10.147a60.438 60.438 0 0 0-.491 6.347A48.62 48.62 0 0 1 12 20.904a48.62 48.62 0 0 1 8.232-4.41 60.46 60.46 0 0 0-.491-6.347m-15.482 0a50.636 50.636 0 0 0-2.658-.813A59.906 59.906 0 0 1 12 3.493a59.903 59.903 0 0 1 10.399 5.84c-.896.248-1.783.52-2.658.814m-15.482 0A50.717 50.717 0 0 1 12 13.489a50.702 50.702 0 0 1 7.74-3.342"
              />
            </svg>
          </div>
          <div class="min-w-0">
            <div class="flex items-center gap-2 flex-wrap">
              <h1 class="text-xl sm:text-2xl font-extrabold text-slate-900 truncate">
                {activePuskesmas.name}
              </h1>
              <span
                class="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-bold
                  {realtimeStatus === 'SUBSCRIBED'
                  ? 'bg-emerald-100 text-emerald-700 border border-emerald-200'
                  : 'bg-amber-100 text-amber-700 border border-amber-200'}"
              >
                <span
                  class="w-2 h-2 rounded-full {realtimeStatus === 'SUBSCRIBED'
                    ? 'bg-emerald-500 animate-pulse'
                    : 'bg-amber-500'}"
                ></span>
                {realtimeStatus === 'SUBSCRIBED' ? 'LIVE' : 'SINKRON'}
              </span>
            </div>
            <p class="text-xs sm:text-sm text-slate-500 truncate">
              {formatDateWIB(now)}
            </p>
          </div>
        </div>

        <div class="flex flex-wrap items-center gap-2 sm:gap-3">
          {#if puskesmasList.length > 1}
            <select
              aria-label="Pilih Puskesmas"
              value={activePuskesmas.puskesmas_id}
              onchange={(e) => selectPuskesmas(e.currentTarget.value, true)}
              class="px-3 py-2 rounded-xl bg-slate-50 border border-slate-200 text-slate-700 text-sm font-semibold focus:outline-none focus:ring-2 focus:ring-emerald-500/30 focus:border-emerald-500"
            >
              {#each puskesmasList as pkm}
                <option value={pkm.puskesmas_id}>{pkm.name}</option>
              {/each}
            </select>
          {/if}

          <button
            onclick={toggleSound}
            class="inline-flex items-center gap-2 px-3.5 py-2 rounded-xl text-sm font-bold transition-all active:scale-95 shadow-sm
              {soundEnabled
              ? 'bg-emerald-600 text-white hover:bg-emerald-700 shadow-emerald-600/20'
              : 'bg-amber-500 text-white hover:bg-amber-600 animate-pulse'}"
          >
            {#if soundEnabled}
              <svg
                class="w-4 h-4 sm:w-5 sm:h-5"
                fill="none"
                viewBox="0 0 24 24"
                stroke="currentColor"
                stroke-width="2"
              >
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  d="M19.114 5.636a9 9 0 0 1 0 12.728M16.463 8.288a5.25 5.25 0 0 1 0 7.424M6.75 8.25l4.72-4.72a.75.75 0 0 1 1.28.53v15.88a.75.75 0 0 1-1.28.53l-4.72-4.72H4.51c-.88 0-1.704-.507-1.938-1.354A9.009 9.009 0 0 1 2.25 12c0-.83.112-1.633.322-2.396C2.806 8.756 3.63 8.25 4.51 8.25H6.75Z"
                />
              </svg>
              <span>Suara ON</span>
            {:else}
              <svg
                class="w-4 h-4 sm:w-5 sm:h-5"
                fill="none"
                viewBox="0 0 24 24"
                stroke="currentColor"
                stroke-width="2"
              >
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  d="M17.25 9.75 19.5 12m0 0 2.25 2.25M19.5 12l2.25-2.25M19.5 12l-2.25 2.25m-10.5-6 4.72-4.72a.75.75 0 0 1 1.28.53v15.88a.75.75 0 0 1-1.28.53l-4.72-4.72H4.51c-.88 0-1.704-.507-1.938-1.354A9.009 9.009 0 0 1 2.25 12c0-.83.112-1.633.322-2.396C2.806 8.756 3.63 8.25 4.51 8.25H6.75Z"
                />
              </svg>
              <span>Aktifkan Suara</span>
            {/if}
          </button>

          <button
            onclick={toggleFullscreen}
            class="inline-flex items-center gap-1.5 px-3 py-2 rounded-xl bg-white hover:bg-slate-100 border border-slate-200 text-slate-700 text-sm font-semibold transition-colors shadow-sm"
            title={isFullscreen ? 'Keluar Layar Penuh' : 'Layar Penuh'}
          >
            <svg
              class="w-4 h-4 sm:w-5 sm:h-5"
              fill="none"
              viewBox="0 0 24 24"
              stroke="currentColor"
              stroke-width="2"
            >
              {#if isFullscreen}
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  d="M9 9V4.5M9 9H4.5M9 9 3.75 3.75M9 15v4.5M9 15H4.5M9 15l-5.25 5.25M15 9h4.5M15 9V4.5M15 9l5.25-5.25M15 15h4.5M15 15v4.5m0-4.5 5.25 5.25"
                />
              {:else}
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  d="M3.75 3.75v4.5m0-4.5h4.5m-4.5 0L9 9M3.75 20.25v-4.5m0 4.5h4.5m-4.5 0L9 15M20.25 3.75h-4.5m4.5 0v4.5m0-4.5L15 9m5.25 11.25h-4.5m4.5 0v-4.5m0 4.5L15 15"
                />
              {/if}
            </svg>
            <span class="hidden sm:inline">{isFullscreen ? 'Normal' : 'Fullscreen'}</span>
          </button>

          <div
            class="px-3.5 py-1.5 rounded-xl bg-emerald-50 border border-emerald-200 text-right"
          >
            <div class="font-mono text-xl sm:text-2xl font-extrabold text-emerald-700 leading-none">
              {formatTimeWIB(now)}
            </div>
            <div class="text-[10px] font-bold text-emerald-600/80 tracking-widest mt-0.5">
              WIB
            </div>
          </div>
        </div>
      </div>
    </header>

    <!-- Status Banners -->
    {#if error}
      <div class="max-w-[1800px] w-full mx-auto px-4 sm:px-6 lg:px-8 pt-4">
        <div
          class="px-4 py-3 rounded-2xl bg-red-50 border border-red-200 text-red-700 text-sm flex items-center justify-between gap-3 shadow-sm"
        >
          <span class="font-medium">{error}</span>
          <button
            onclick={() => loadQueueDisplay()}
            class="px-3 py-1 rounded-lg bg-red-100 hover:bg-red-200 text-red-800 text-xs font-bold transition-colors flex-shrink-0"
          >
            Coba Lagi
          </button>
        </div>
      </div>
    {:else if migrationNotice}
      <div class="max-w-[1800px] w-full mx-auto px-4 sm:px-6 lg:px-8 pt-4">
        <div
          class="px-4 py-2.5 rounded-2xl bg-amber-50 border border-amber-200 text-amber-800 text-xs sm:text-sm flex items-center justify-between gap-3"
        >
          <span>{migrationNotice}</span>
          <button
            onclick={() => (migrationNotice = '')}
            class="text-amber-700 hover:text-amber-900 font-bold text-xs px-2 py-0.5 rounded hover:bg-amber-100"
          >
            Tutup
          </button>
        </div>
      </div>
    {/if}

    <!-- Main TV Content -->
    <main class="flex-1 p-4 sm:p-6 lg:p-8 flex flex-col gap-6 max-w-[1800px] w-full mx-auto">
      <!-- Hero Card: Sedang Dipanggil -->
      <section
        class="rounded-3xl p-6 sm:p-8 lg:p-10 border-2 transition-all duration-300 relative overflow-hidden
          {activeCall
          ? isFlashing
            ? 'bg-gradient-to-br from-emerald-500 via-teal-600 to-cyan-600 border-amber-300 text-white shadow-2xl shadow-emerald-500/30'
            : 'bg-gradient-to-br from-emerald-600 via-teal-600 to-emerald-700 border-emerald-400 text-white shadow-xl shadow-emerald-600/20'
          : 'bg-white border-emerald-200/90 text-slate-900 shadow-lg shadow-slate-200/60'}"
      >
        <div class="flex flex-wrap items-center justify-between gap-3 mb-6">
          <span
            class="inline-flex items-center gap-2 px-4 py-1.5 rounded-full text-xs sm:text-sm font-extrabold uppercase tracking-wider
              {activeCall
              ? 'bg-white text-emerald-700 shadow-sm'
              : 'bg-emerald-50 text-emerald-700 border border-emerald-200'}"
          >
            <span
              class="w-2.5 h-2.5 rounded-full {activeCall
                ? 'bg-emerald-500 animate-ping'
                : 'bg-emerald-400'}"
            ></span>
            Sedang Dipanggil
          </span>

          <div class="flex flex-wrap items-center gap-2 sm:gap-3 text-xs sm:text-sm">
            <span
              class="px-3.5 py-1.5 rounded-xl font-semibold
                {activeCall
                ? 'bg-white/15 text-white backdrop-blur-sm'
                : 'bg-amber-50 text-amber-800 border border-amber-200'}"
            >
              Menunggu: <span class="font-extrabold">{totalWaiting}</span>
            </span>
            <span
              class="px-3.5 py-1.5 rounded-xl font-semibold
                {activeCall
                ? 'bg-white/15 text-white backdrop-blur-sm'
                : 'bg-emerald-50 text-emerald-800 border border-emerald-200'}"
            >
              Selesai: <span class="font-extrabold">{totalCompleted}</span>
            </span>
            {#if loadingQueue}
              <span class="text-xs opacity-75">Memperbarui...</span>
            {/if}
          </div>
        </div>

        {#if activeCall}
          <div class="grid grid-cols-1 lg:grid-cols-12 gap-6 items-center">
            <div class="lg:col-span-7 text-center lg:text-left">
              <p class="text-xs sm:text-sm uppercase tracking-widest text-emerald-100 font-bold mb-2">
                Nomor Antrian
              </p>
              <div
                class="font-mono text-5xl sm:text-7xl xl:text-8xl font-black tracking-wider text-white leading-none break-all drop-shadow-sm"
              >
                {activeCall.queue_number}
              </div>
            </div>

            <div
              class="lg:col-span-5 bg-white/15 backdrop-blur-md rounded-2xl p-5 sm:p-6 border border-white/25 space-y-4"
            >
              <div>
                <p class="text-xs uppercase tracking-widest text-emerald-100 font-semibold">
                  Nama Pasien
                </p>
                <p class="text-2xl sm:text-3xl font-extrabold text-white mt-1 truncate">
                  {activeCall.patient_name || '-'}
                </p>
              </div>
              <div class="h-px bg-white/20"></div>
              <div class="flex flex-wrap items-end justify-between gap-4">
                <div>
                  <p class="text-xs uppercase tracking-widest text-emerald-100 font-semibold">
                    Poli Tujuan
                  </p>
                  <p class="text-xl sm:text-2xl font-extrabold text-amber-200 mt-1">
                    {activeCall.clinic_name || 'Poli Umum'}
                  </p>
                </div>
                <div class="text-right">
                  {#if activeCall.call_times > 0}
                    <span
                      class="inline-block px-3 py-1 rounded-lg bg-amber-300 text-slate-900 text-xs sm:text-sm font-extrabold shadow-sm"
                    >
                      Panggilan ke-{activeCall.call_times}
                    </span>
                  {/if}
                  {#if activeCall.called_at}
                    <p class="text-xs sm:text-sm text-emerald-50 font-mono mt-1.5">
                      {formatCalledTime(activeCall.called_at)}
                    </p>
                  {/if}
                </div>
              </div>
            </div>
          </div>
        {:else}
          <div class="py-8 sm:py-10 text-center space-y-3">
            <div
              class="w-16 h-16 mx-auto rounded-2xl bg-emerald-50 border border-emerald-200 flex items-center justify-center text-emerald-600"
            >
              <svg class="w-8 h-8" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.8">
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  d="M14.857 17.082a23.848 23.848 0 0 0 5.454-1.31A8.967 8.967 0 0 1 18 9.75V9A6 6 0 0 0 6 9v.75a8.967 8.967 0 0 1-2.312 6.022c1.733.64 3.56 1.085 5.455 1.31m5.714 0a24.255 24.255 0 0 1-5.714 0m5.714 0a3 3 0 1 1-5.714 0"
                />
              </svg>
            </div>
            <p class="text-2xl sm:text-3xl font-extrabold text-slate-800">
              Belum Ada Antrian yang Dipanggil
            </p>
            <p class="text-sm sm:text-base text-slate-500 max-w-xl mx-auto">
              Nomor antrian pasien akan tampil secara otomatis dan berbunyi saat petugas memanggil dari halaman Rawat Jalan atau Registrasi.
            </p>
          </div>
        {/if}
      </section>

      <!-- Per-Clinic Grid -->
      <section class="flex-1 flex flex-col gap-4">
        <div class="flex items-center justify-between">
          <h2 class="text-lg sm:text-xl font-extrabold text-slate-800">
            Antrian Per Poli
          </h2>
          <span
            class="text-xs sm:text-sm font-semibold px-3 py-1 rounded-full bg-white border border-slate-200 text-slate-600"
          >
            {clinicCards.length} Poli Aktif
          </span>
        </div>

        {#if clinicCards.length === 0}
          <div
            class="rounded-2xl bg-white border border-slate-200 p-10 text-center text-slate-500 text-base shadow-sm"
          >
            Belum ada data poli untuk Puskesmas ini.
          </div>
        {:else}
          <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4 gap-4 sm:gap-5">
            {#each clinicCards as card}
              <div
                class="rounded-2xl bg-white border p-5 flex flex-col justify-between gap-4 transition-all shadow-sm hover:shadow-md
                  {card.called
                  ? 'border-emerald-400 ring-2 ring-emerald-100'
                  : 'border-slate-200/90'}"
              >
                <div class="flex items-start justify-between gap-2">
                  <h3 class="text-base sm:text-lg font-extrabold text-slate-800 leading-snug">
                    {card.name}
                  </h3>
                  <span
                    class="px-2.5 py-1 rounded-full text-xs font-bold flex-shrink-0
                      {card.waiting.length > 0
                      ? 'bg-sky-50 text-sky-700 border border-sky-200'
                      : 'bg-slate-100 text-slate-500'}"
                  >
                    {card.waiting.length} Menunggu
                  </span>
                </div>

                <div
                  class="rounded-xl p-4 border
                    {card.called
                    ? 'bg-emerald-50/80 border-emerald-200'
                    : 'bg-slate-50 border-slate-200/70'}"
                >
                  <p class="text-[11px] uppercase tracking-wider text-slate-500 font-bold">
                    Dipanggil Saat Ini
                  </p>
                  {#if card.called}
                    <p
                      class="font-mono text-2xl sm:text-3xl font-black text-emerald-700 tracking-wide mt-1"
                    >
                      {card.called.queue_number}
                    </p>
                    <p class="text-sm text-slate-700 font-semibold mt-1 truncate">
                      {card.called.patient_name || '-'}
                    </p>
                  {:else}
                    <p class="font-mono text-2xl font-bold text-slate-300 mt-1">—</p>
                    <p class="text-xs text-slate-400 mt-1">Menunggu panggilan</p>
                  {/if}
                </div>

                <div>
                  <p class="text-[11px] uppercase tracking-wider text-slate-500 font-bold mb-2">
                    Antrian Berikutnya
                  </p>
                  {#if card.waiting.length === 0}
                    <p class="text-xs sm:text-sm text-slate-400">Tidak ada antrian menunggu</p>
                  {:else}
                    <div class="flex flex-wrap gap-1.5">
                      {#each card.waiting.slice(0, 4) as nextItem}
                        <span
                          class="font-mono text-xs sm:text-sm font-bold px-2.5 py-1 rounded-lg bg-slate-100 text-slate-700 border border-slate-200"
                        >
                          {nextItem.queue_number}
                        </span>
                      {/each}
                      {#if card.waiting.length > 4}
                        <span
                          class="text-xs font-semibold px-2 py-1 rounded-lg bg-slate-50 text-slate-500 self-center"
                        >
                          +{card.waiting.length - 4} lainnya
                        </span>
                      {/if}
                    </div>
                  {/if}
                </div>
              </div>
            {/each}
          </div>
        {/if}
      </section>
    </main>
  {/if}
</div>

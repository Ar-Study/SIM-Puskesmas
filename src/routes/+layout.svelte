<script>
  import { goto } from "$app/navigation";
  import { base } from "$app/paths";
  import { page } from "$app/state";
  import { supabase } from "$lib/supabase";
  import { getCurrentUser, signOut, canAccessPath } from "$lib/auth";
  import { ROLES } from "$lib/utils/constants";
  import { isBridgingEnabled, isUkmEnabled } from "$lib/config/features";
  import { onMount } from "svelte";
  import "../app.css";

  let { children } = $props();

  let user = $state(null);
  let profile = $state(null);
  let loading = $state(true);
  let sidebarOpen = $state(false);
  let sidebarCollapsed = $state(false);
  let activeDropdown = $state(null);
  let searchOpen = $state(false);
  let searchQuery = $state("");
  let searchInputEl = $state(null);

  let expandedSections = $state({
    frontOffice: true,
    backOffice: true,
    admin: true,
  });

  const navSections = [
    {
      id: "main",
      title: "Utama",
      items: [{ label: "Dashboard", href: "/", icon: "home", keywords: "beranda ringkasan statistik" }],
    },
    {
      id: "frontOffice",
      title: "Pelayanan",
      items: [
        { label: "Antrian Mandiri (APM)", href: "/apm", icon: "tablet", keywords: "kiosk antrean" },
        { label: "Layar Antrian", href: "/antrian", icon: "tv", external: true, keywords: "tv display antrian panggilan" },
        { label: "Registrasi Pasien", href: "/registrasi", icon: "clipboard-plus", keywords: "daftar pasien kunjungan" },
        { label: "IGD / Gawat Darurat", href: "/igd", icon: "siren", keywords: "gawat darurat triase emergensi igd" },
        { label: "Rawat Jalan / Poli", href: "/rawat-jalan", icon: "stethoscope", keywords: "poli periksa cppt diagnosis" },
        { label: "Rekam Medis", href: "/rekam-medis", icon: "file-text", keywords: "rme riwayat medis" },
        { label: "Rawat Inap", href: "/rawat-inap", icon: "hospital-bed", keywords: "ranap bangsal bed admisi" },
        { label: "Laboratorium", href: "/laboratorium", icon: "flask-conical", keywords: "lab sampel hasil" },
        { label: "Radiologi", href: "/radiologi", icon: "scan", keywords: "rontgen xray usg ekg radiologi pencitraan" },
        { label: "Farmasi", href: "/farmasi", icon: "pill", keywords: "obat resep apotek stok" },
        { label: "Kasir / Billing", href: "/kasir", icon: "receipt", keywords: "tagihan bayar invoice" },
        { label: "UKM (Kesehatan Masyarakat)", href: "/ukm", icon: "users", keywords: "ukm kia anc kb imunisasi posyandu gizi stunting p2p surveilans" },
      ],
    },
    {
      id: "backOffice",
      title: "Pelaporan",
      items: [
        { label: "Laporan & Statistik", href: "/laporan", icon: "bar-chart-3", keywords: "kunjungan 10 besar penyakit excel pdf" },
      ],
    },
    {
      id: "admin",
      title: "Administrasi",
      items: [
        { label: "Master Data", href: "/admin", icon: "database", keywords: "poli dokter obat tarif diagnosis user puskesmas" },
        { label: "Audit Trail", href: "/admin/audit-logs", icon: "shield-check", keywords: "audit log aktivitas riwayat perubahan" },
      ],
    },
  ];

  function appPath(path) {
    return `${base}${path}`;
  }

  function stripBase(pathname) {
    if (!base || !pathname.startsWith(base)) return pathname;
    const stripped = pathname.slice(base.length);
    return stripped || "/";
  }

  function isActive(href) {
    const current = stripBase(page.url.pathname);
    if (href === "/") return current === "/";
    return current === href || current.startsWith(href + "/");
  }

  function toggleSection(sectionId) {
    expandedSections[sectionId] = !expandedSections[sectionId];
  }

  async function handleLogout() {
    try {
      await signOut();
      goto(appPath("/login"));
    } catch (err) {
      console.error("Logout failed:", err);
    }
  }

  function closeSidebar() {
    sidebarOpen = false;
  }

  function openQuickSearch() {
    searchOpen = true;
    activeDropdown = null;
    queueMicrotask(() => searchInputEl?.focus());
  }

  function toggleFullscreen() {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen?.();
    } else {
      document.exitFullscreen?.();
    }
  }

  function navigateFromSearch(href) {
    searchOpen = false;
    searchQuery = "";
    goto(appPath(href));
  }

  onMount(() => {
    const onKeyDown = (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        openQuickSearch();
      } else if (e.key === "Escape") {
        searchOpen = false;
        activeDropdown = null;
      }
    };
    window.addEventListener("keydown", onKeyDown);

    (async () => {
      try {
        const currentUser = await getCurrentUser();
        if (currentUser) {
          user = currentUser;
          profile = currentUser.profile;
        }
      } catch (err) {
        console.error("Auth check failed:", err);
      } finally {
        loading = false;
      }
    })();

    let unsubscribe = () => {};
    try {
      const { data } = supabase.auth.onAuthStateChange((event, session) => {
        if (event === "SIGNED_OUT") {
          user = null;
          profile = null;
          goto(appPath("/login"));
        } else if ((event === "SIGNED_IN" || event === "TOKEN_REFRESHED") && session) {
          user = session.user;
          getCurrentUser().then((u) => {
            if (u) {
              user = u;
              profile = u.profile;
            }
          });
        }
      });
      if (data?.subscription) {
        unsubscribe = () => data.subscription.unsubscribe();
      }
    } catch (e) {
      console.warn("Auth state listener failed:", e);
    }

    return () => {
      window.removeEventListener("keydown", onKeyDown);
      unsubscribe();
    };
  });

  const currentPath = $derived(stripBase(page.url.pathname));
  const isLoginPage = $derived(currentPath.startsWith("/login"));
  const isAPMPage = $derived(currentPath.startsWith("/apm"));
  const isAntrianPage = $derived(currentPath.startsWith("/antrian"));
  const isPublicPage = $derived(isLoginPage || isAPMPage || isAntrianPage);

  const roleLabel = $derived(
    profile?.role
      ? ROLES[profile.role] ||
          profile.role.charAt(0).toUpperCase() +
            profile.role.slice(1).replace("_", " ")
      : "",
  );
  const puskesmasName = $derived(
    profile?.puskesmas?.name ||
      (profile?.role === "super_admin"
        ? "Super Admin (Semua Puskesmas)"
        : "Sistem Informasi Puskesmas"),
  );
  const visibleNavSections = $derived(
    navSections
      .map((section) => ({
        ...section,
        items: section.items.filter(
          (item) =>
            (isBridgingEnabled() || !item.href.startsWith("/bridging")) &&
            (isUkmEnabled() || !item.href.startsWith("/ukm")) &&
            canAccessPath(profile?.role, item.href),
        ),
      }))
      .filter((section) => section.items.length > 0),
  );
  const quickSearchResults = $derived.by(() => {
    const q = searchQuery.trim().toLowerCase();
    const flat = visibleNavSections.flatMap((s) =>
      s.items.map((item) => ({ ...item, group: s.title })),
    );
    if (!q) return flat;
    return flat.filter(
      (item) =>
        item.label.toLowerCase().includes(q) ||
        item.group.toLowerCase().includes(q) ||
        item.keywords?.toLowerCase().includes(q),
    );
  });
  const canAccessCurrentRoute = $derived(
    !profile?.role || isPublicPage || canAccessPath(profile.role, currentPath),
  );
  const userInitials = $derived(
    profile?.full_name
      ? profile.full_name
          .split(" ")
          .map((n) => n[0])
          .join("")
          .toUpperCase()
          .slice(0, 2)
      : profile?.email?.slice(0, 2).toUpperCase() || "??",
  );

  $effect(() => {
    if (!loading && !user && !isPublicPage) {
      goto(appPath("/login"));
      return;
    }
    if (!isBridgingEnabled() && currentPath.startsWith("/bridging")) {
      goto(appPath("/"));
      return;
    }
    if (!isUkmEnabled() && currentPath.startsWith("/ukm")) {
      goto(appPath("/"));
    }
  });
</script>

{#if isPublicPage}
  {@render children()}
{:else if loading}
  <div class="flex items-center justify-center min-h-screen bg-[#f9fafb]">
    <div class="flex flex-col items-center gap-3">
      <div
        class="w-10 h-10 border-4 border-primary-100 border-t-primary-600 rounded-full animate-spin"
      ></div>
      <p class="text-sm text-gray-500 font-medium">Memuat SMARTHEALTH...</p>
    </div>
  </div>
{:else if !user}
  {@render children()}
{:else}
  <div class="flex h-screen overflow-hidden bg-[#f9fafb] print:h-auto print:overflow-visible">
    {#if sidebarOpen}
      <button
        type="button"
        class="fixed inset-0 bg-black/40 backdrop-blur-[1px] z-40 lg:hidden transition-opacity"
        onclick={closeSidebar}
        aria-label="Tutup sidebar"
      ></button>
    {/if}

    <!-- Sidebar (DropX Responsive Pattern: drawer below lg, relative flex rail on lg+) -->
    <aside
      class="print:hidden fixed inset-y-0 left-0 z-50 flex flex-col border-r border-gray-200/80 bg-white transition-all duration-200
        lg:relative lg:z-auto
        {sidebarCollapsed ? 'w-[64px]' : 'w-[252px]'}
        {sidebarOpen ? 'translate-x-0' : '-translate-x-full lg:translate-x-0'}"
    >
      <!-- Brand Header -->
      <div
        class="flex h-[68px] items-center justify-between border-b border-gray-200/80 px-4 {sidebarCollapsed
          ? 'lg:justify-center lg:px-2'
          : ''}"
      >
        <a
          href={appPath("/")}
          onclick={closeSidebar}
          class="flex items-center gap-2.5 min-w-0"
          aria-label="SMARTHEALTH Dashboard"
        >
          <div
            class="flex items-center justify-center w-9 h-9 rounded-lg gradient-primary text-white shadow-card flex-shrink-0"
          >
            <svg
              class="w-5 h-5"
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
          {#if !sidebarCollapsed}
            <div class="flex flex-col min-w-0">
              <span class="text-sm font-bold tracking-tight text-gray-900 truncate">
                SMART<span class="text-primary-600">HEALTH</span>
              </span>
              <span class="text-2xs text-gray-500 font-medium truncate">
                {puskesmasName}
              </span>
            </div>
          {/if}
        </a>

        <button
          type="button"
          onclick={closeSidebar}
          class="rounded-md p-1.5 text-gray-400 hover:bg-gray-100 hover:text-gray-700 lg:hidden"
          aria-label="Tutup menu"
        >
          <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
            <path stroke-linecap="round" stroke-linejoin="round" d="M6 18 18 6M6 6l12 12" />
          </svg>
        </button>
      </div>

      <!-- Navigation -->
      <nav class="flex-1 overflow-y-auto px-3 py-4 scrollbar-thin" aria-label="Navigasi utama">
        <div class="space-y-5">
          {#each visibleNavSections as section}
            <div>
              {#if section.title && !sidebarCollapsed}
                <button
                  type="button"
                  class="flex items-center justify-between w-full px-3 mb-1.5 text-2xs font-semibold uppercase tracking-widest text-gray-400 hover:text-gray-600 transition-colors"
                  onclick={() => toggleSection(section.id)}
                >
                  <span>{section.title}</span>
                  <svg
                    class="w-3 h-3 transition-transform duration-200 {expandedSections[section.id]
                      ? 'rotate-180'
                      : ''}"
                    fill="none"
                    viewBox="0 0 24 24"
                    stroke="currentColor"
                    stroke-width="2"
                  >
                    <path stroke-linecap="round" stroke-linejoin="round" d="m19.5 8.25-7.5 7.5-7.5-7.5" />
                  </svg>
                </button>
              {:else if section.title}
                <div class="mb-2 flex justify-center">
                  <div class="w-5 h-px bg-gray-200"></div>
                </div>
              {/if}

              {#if !section.title || expandedSections[section.id] || sidebarCollapsed}
                <ul class="space-y-0.5">
                  {#each section.items as item}
                    {@const active = isActive(item.href)}
                    <li>
                      <a
                        href={appPath(item.href)}
                        target={item.external ? "_blank" : undefined}
                        rel={item.external ? "noopener noreferrer" : undefined}
                        onclick={closeSidebar}
                        title={sidebarCollapsed ? item.label : undefined}
                        aria-label={sidebarCollapsed ? item.label : undefined}
                        aria-current={active ? "page" : undefined}
                        class="group flex w-full items-center gap-3 rounded-md px-3 py-[7px] text-[13px] font-medium transition-colors duration-150
                          {active
                          ? 'bg-primary-50 text-primary-600 font-semibold'
                          : 'text-gray-600 hover:bg-gray-100 hover:text-gray-900'}
                          {sidebarCollapsed ? 'justify-center px-2' : ''}"
                      >
                        <span
                          class="flex-shrink-0 {active
                            ? 'text-primary-600'
                            : 'text-gray-400 group-hover:text-gray-700'}"
                        >
                          {#if item.icon === "home"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="m2.25 12 8.954-8.955c.44-.439 1.152-.439 1.591 0L21.75 12M4.5 9.75v10.125c0 .621.504 1.125 1.125 1.125H9.75v-4.875c0-.621.504-1.125 1.125-1.125h2.25c.621 0 1.125.504 1.125 1.125V21h4.125c.621 0 1.125-.504 1.125-1.125V9.75M8.25 21h8.25" /></svg>
                          {:else if item.icon === "tablet"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M10.5 19.5h3m-6.75 2.25h10.5a2.25 2.25 0 0 0 2.25-2.25v-15a2.25 2.25 0 0 0-2.25-2.25H6.75A2.25 2.25 0 0 0 4.5 4.5v15a2.25 2.25 0 0 0 2.25 2.25Z" /></svg>
                          {:else if item.icon === "tv"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M6 20.25h12m-7.5-3v3m3-3v3m-10.125-3h17.25c.621 0 1.125-.504 1.125-1.125V4.875c0-.621-.504-1.125-1.125-1.125H3.375c-.621 0-1.125.504-1.125 1.125v11.25c0 .621.504 1.125 1.125 1.125Z" /></svg>
                          {:else if item.icon === "clipboard-plus"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M9 12h3.75M9 15h3.75M9 18h3.75m3 .75H18a2.25 2.25 0 0 0 2.25-2.25V6.108c0-1.135-.845-2.098-1.976-2.192a48.424 48.424 0 0 0-1.123-.08m-5.801 0c-.065.21-.1.433-.1.664 0 .414.336.75.75.75h4.5a.75.75 0 0 0 .75-.75 2.25 2.25 0 0 0-.1-.664m-5.8 0A2.251 2.251 0 0 1 13.5 2.25H15c1.012 0 1.867.668 2.15 1.586m-5.8 0c-.376.023-.75.05-1.124.08C9.095 4.01 8.25 4.973 8.25 6.108V8.25m0 0H4.875c-.621 0-1.125.504-1.125 1.125v11.25c0 .621.504 1.125 1.125 1.125h9.75c.621 0 1.125-.504 1.125-1.125V9.375c0-.621-.504-1.125-1.125-1.125H8.25Z" /></svg>
                          {:else if item.icon === "stethoscope"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6A2.25 2.25 0 0 1 6 3.75h2.25A2.25 2.25 0 0 1 10.5 6v2.25a2.25 2.25 0 0 1-2.25 2.25H6a2.25 2.25 0 0 1-2.25-2.25V6Zm0 9.75A2.25 2.25 0 0 1 6 13.5h2.25a2.25 2.25 0 0 1 2.25 2.25V18a2.25 2.25 0 0 1-2.25 2.25H6A2.25 2.25 0 0 1 3.75 18v-2.25ZM13.5 6a2.25 2.25 0 0 1 2.25-2.25H18A2.25 2.25 0 0 1 20.25 6v2.25A2.25 2.25 0 0 1 18 10.5h-2.25a2.25 2.25 0 0 1-2.25-2.25V6Zm0 9.75a2.25 2.25 0 0 1 2.25-2.25H18a2.25 2.25 0 0 1 2.25 2.25V18A2.25 2.25 0 0 1 18 20.25h-2.25a2.25 2.25 0 0 1-2.25-2.25v-2.25Z" /></svg>
                          {:else if item.icon === "file-text"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M19.5 14.25v-2.625a3.375 3.375 0 0 0-3.375-3.375h-1.5A1.125 1.125 0 0 1 13.5 7.125v-1.5a3.375 3.375 0 0 0-3.375-3.375H8.25m0 12.75h7.5m-7.5 3H12M10.5 2.25H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 0 0-9-9Z" /></svg>
                          {:else if item.icon === "hospital-bed"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M9 17.25v1.007a3 3 0 0 1-.879 2.122L7.5 21h9l-.621-.621A3 3 0 0 1 15 18.257V17.25m6-12V15a2.25 2.25 0 0 1-2.25 2.25H5.25A2.25 2.25 0 0 1 3 15V5.25m18 0A2.25 2.25 0 0 0 18.75 3H5.25A2.25 2.25 0 0 0 3 5.25m18 0V12a2.25 2.25 0 0 1-2.25 2.25H5.25A2.25 2.25 0 0 1 3 12V5.25" /></svg>
                          {:else if item.icon === "flask-conical"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M9.75 3.104v5.714a2.25 2.25 0 0 1-.659 1.591L5 14.5M9.75 3.104c-.251.023-.501.05-.75.082m.75-.082a24.301 24.301 0 0 1 4.5 0m0 0v5.714c0 .597.237 1.17.659 1.591L19.8 15.3M14.25 3.104c.251.023.501.05.75.082M19.8 15.3l-1.57.393A9.065 9.065 0 0 1 12 15a9.065 9.065 0 0 0-6.23.693L5 14.5m14.8.8 1.402 1.402c1.232 1.232.65 3.318-1.067 3.611A48.309 48.309 0 0 1 12 21c-2.773 0-5.491-.235-8.135-.687-1.718-.293-2.3-2.379-1.067-3.61L5 14.5" /></svg>
                          {:else if item.icon === "siren"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M12 9v3.75m0-10.036A11.959 11.959 0 0 1 3.598 6 11.99 11.99 0 0 0 3 9.75c0 5.592 3.824 10.29 9 11.622 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.57-.598-3.75h-.152c-3.196 0-6.1-1.25-8.25-3.286ZM12 15.75h.007v.008H12v-.008Z" /></svg>
                          {:else if item.icon === "scan"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M7.5 3.75H6A2.25 2.25 0 0 0 3.75 6v1.5M16.5 3.75H18A2.25 2.25 0 0 1 20.25 6v1.5m0 9V18A2.25 2.25 0 0 1 18 20.25h-1.5m-9 0H6A2.25 2.25 0 0 1 3.75 18v-1.5M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z" /></svg>
                          {:else if item.icon === "pill"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M19.5 12c0-1.232-.046-2.453-.138-3.662a4.006 4.006 0 0 0-3.7-3.7 48.678 48.678 0 0 0-7.324 0 4.006 4.006 0 0 0-3.7 3.7c-.017.22-.032.441-.046.662M19.5 12l3-3m-3 3-3-3m-12 3c0 1.232.046 2.453.138 3.662a4.006 4.006 0 0 0 3.7 3.7 48.656 48.656 0 0 0 7.324 0 4.006 4.006 0 0 0 3.7-3.7c.017-.22.032-.441.046-.662M4.5 12l3 3m-3-3-3 3" /></svg>
                          {:else if item.icon === "receipt"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M2.25 18.75a60.07 60.07 0 0 1 15.797 2.101c.727.198 1.453-.342 1.453-1.096V18.75M3.75 4.5v.75A.75.75 0 0 1 3 6h-.75m0 0v-.375c0-.621.504-1.125 1.125-1.125H20.25M2.25 6v9m18-10.5v.75c0 .414.336.75.75.75h.75m-1.5-1.5h.375c.621 0 1.125.504 1.125 1.125v9.75c0 .621-.504 1.125-1.125 1.125h-.375m1.5-1.5H21a.75.75 0 0 0-.75.75v.75m0 0H3.75m0 0h-.375a1.125 1.125 0 0 1-1.125-1.125V15m1.5 1.5v-.75A.75.75 0 0 0 3 15h-.75M15 10.5a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z" /></svg>
                          {:else if item.icon === "bar-chart-3"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M3 13.125C3 12.504 3.504 12 4.125 12h2.25c.621 0 1.125.504 1.125 1.125v6.75C7.5 20.496 6.996 21 6.375 21h-2.25A1.125 1.125 0 0 1 3 19.875v-6.75ZM9.75 8.625c0-.621.504-1.125 1.125-1.125h2.25c.621 0 1.125.504 1.125 1.125v11.25c0 .621-.504 1.125-1.125 1.125h-2.25a1.125 1.125 0 0 1-1.125-1.125V8.625ZM16.5 4.125c0-.621.504-1.125 1.125-1.125h2.25C20.496 3 21 3.504 21 4.125v15.75c0 .621-.504 1.125-1.125 1.125h-2.25a1.125 1.125 0 0 1-1.125-1.125V4.125Z" /></svg>
                          {:else if item.icon === "database"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M20.25 6.375c0 2.278-3.694 4.125-8.25 4.125S3.75 8.653 3.75 6.375m16.5 0c0-2.278-3.694-4.125-8.25-4.125S3.75 4.097 3.75 6.375m16.5 0v11.25c0 2.278-3.694 4.125-8.25 4.125s-8.25-1.847-8.25-4.125V6.375" /></svg>
                          {:else if item.icon === "shield-check"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75 11.25 15 15 9.75m-3-7.036A11.959 11.959 0 0 1 3.598 6 11.99 11.99 0 0 0 3 9.749c0 5.592 3.824 10.29 9 11.623 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.571-.598-3.751h-.152c-3.196 0-6.1-1.248-8.25-3.285Z" /></svg>
                          {:else if item.icon === "users"}
                            <svg class="w-[17px] h-[17px]" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75"><path stroke-linecap="round" stroke-linejoin="round" d="M18 18.72a9.094 9.094 0 0 0 3.741-.479 3 3 0 0 0-4.682-2.72m.94 3.198.001.031c0 .225-.012.447-.037.666A11.944 11.944 0 0 1 12 21c-2.17 0-4.207-.576-5.963-1.584A6.062 6.062 0 0 1 6 18.719m12 0a5.971 5.971 0 0 0-.941-3.197m0 0A5.995 5.995 0 0 0 12 12.75a5.995 5.995 0 0 0-5.058 2.772m0 0a3 3 0 0 0-4.681 2.72 8.986 8.986 0 0 0 3.74.477m.94-3.197a5.971 5.971 0 0 0-.94 3.197M15 6.75a3 3 0 1 1-6 0 3 3 0 0 1 6 0Zm6 3a2.25 2.25 0 1 1-4.5 0 2.25 2.25 0 0 1 4.5 0Zm-13.5 0a2.25 2.25 0 1 1-4.5 0 2.25 2.25 0 0 1 4.5 0Z" /></svg>
                          {/if}
                        </span>
                        {#if !sidebarCollapsed}
                          <span class="flex-1 truncate">{item.label}</span>
                        {/if}
                      </a>
                    </li>
                  {/each}
                </ul>
              {/if}
            </div>
          {/each}
        </div>
      </nav>
    </aside>

    <!-- Main Content Column (min-w-0 prevents horizontal overflow across viewports) -->
    <div class="flex flex-1 flex-col min-w-0 overflow-hidden print:overflow-visible">
      <!-- Top Header (DropX 68px Sticky Glass Bar) -->
      <header
        class="print:hidden sticky top-0 z-30 border-b border-gray-200/80 bg-white/95 px-4 backdrop-blur supports-[backdrop-filter]:bg-white/85 lg:px-5"
      >
        <div class="flex h-[68px] items-center justify-between gap-3">
          <div class="flex flex-1 items-center gap-2 sm:gap-3 min-w-0">
            <button
              type="button"
              class="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg border border-gray-200/80 bg-gray-50 text-gray-500 shadow-card transition-colors hover:border-primary-300 hover:bg-primary-50 hover:text-primary-600 lg:hidden"
              onclick={() => (sidebarOpen = !sidebarOpen)}
              aria-label="Buka menu navigasi"
            >
              <svg class="h-5 w-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6.75h16.5M3.75 12h16.5m-16.5 5.25h16.5" />
              </svg>
            </button>

            <button
              type="button"
              class="hidden h-9 w-9 shrink-0 items-center justify-center rounded-lg border border-gray-200/80 bg-gray-50 text-gray-500 shadow-card transition-colors hover:border-primary-300 hover:bg-primary-50 hover:text-primary-600 lg:flex"
              onclick={() => (sidebarCollapsed = !sidebarCollapsed)}
              aria-label={sidebarCollapsed ? "Perluas sidebar" : "Kecilkan sidebar"}
            >
              {#if sidebarCollapsed}
                <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M3.75 6.75h16.5M3.75 12h16.5m-16.5 5.25h16.5" />
                </svg>
              {:else}
                <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M15.75 19.5 8.25 12l7.5-7.5" />
                </svg>
              {/if}
            </button>

            <!-- Quick Menu Search (Ctrl + K) -->
            <div class="relative flex-1 max-w-md lg:max-w-lg min-w-0">
              {#if searchOpen}
                <button
                  type="button"
                  class="fixed inset-0 z-30"
                  onclick={() => (searchOpen = false)}
                  aria-label="Tutup pencarian"
                ></button>
                <div class="relative z-40">
                  <div class="flex h-10 items-center gap-2 rounded-xl border border-primary-300 bg-white px-3 shadow-card ring-4 ring-primary-500/10">
                    <svg class="h-4 w-4 text-gray-400 shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                      <path stroke-linecap="round" stroke-linejoin="round" d="m21 21-5.197-5.197m0 0A7.5 7.5 0 1 0 5.196 5.196a7.5 7.5 0 0 0 10.607 10.607Z" />
                    </svg>
                    <input
                      bind:this={searchInputEl}
                      type="text"
                      bind:value={searchQuery}
                      placeholder="Cari menu layanan, farmasi, kasir, laporan..."
                      class="flex-1 bg-transparent text-sm outline-none placeholder:text-gray-400 min-w-0"
                      onkeydown={(e) => {
                        if (e.key === "Enter" && quickSearchResults.length > 0) {
                          navigateFromSearch(quickSearchResults[0].href);
                        }
                      }}
                    />
                  </div>
                  <div class="absolute left-0 right-0 top-full mt-2 max-h-72 overflow-y-auto rounded-xl border border-gray-200 bg-white p-1.5 shadow-dropdown z-50">
                    {#each quickSearchResults as item}
                      <button
                        type="button"
                        onclick={() => navigateFromSearch(item.href)}
                        class="flex w-full items-center justify-between rounded-lg px-3 py-2 text-left text-sm hover:bg-primary-50 hover:text-primary-700 transition-colors"
                      >
                        <span class="font-medium text-gray-800">{item.label}</span>
                        <span class="text-2xs text-gray-400 uppercase tracking-wider">{item.group}</span>
                      </button>
                    {:else}
                      <p class="px-3 py-4 text-center text-xs text-gray-400">Menu tidak ditemukan</p>
                    {/each}
                  </div>
                </div>
              {:else}
                <button
                  type="button"
                  onclick={openQuickSearch}
                  class="flex h-10 w-full items-center gap-2 rounded-xl border border-gray-200/80 bg-[#f9fafb] px-3 text-sm text-gray-500 shadow-card transition-colors hover:border-primary-300 hover:text-gray-800"
                  aria-label="Cari menu cepat"
                >
                  <svg class="h-4 w-4 shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="m21 21-5.197-5.197m0 0A7.5 7.5 0 1 0 5.196 5.196a7.5 7.5 0 0 0 10.607 10.607Z" />
                  </svg>
                  <span class="hidden flex-1 text-left truncate sm:inline">
                    Cari menu layanan, farmasi, laporan...
                  </span>
                  <kbd class="ml-auto hidden rounded-md border border-gray-200 bg-white px-1.5 py-0.5 text-2xs font-semibold text-gray-500 sm:inline shrink-0">
                    Ctrl K
                  </kbd>
                </button>
              {/if}
            </div>
          </div>

          <!-- Right Controls (Puskesmas Pill + Actions + User Menu) -->
          <div class="ml-auto flex items-center gap-2 sm:gap-2.5 shrink-0">
            <!-- Puskesmas Tenant Pill -->
            {#if profile?.puskesmas?.name}
              <span
                class="hidden xl:inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-200/80 max-w-[220px] truncate shrink-0"
              >
                <span class="w-1.5 h-1.5 rounded-full bg-emerald-500 shrink-0"></span>
                <span class="truncate">{profile.puskesmas.name}</span>
              </span>
            {:else if profile?.role === "super_admin"}
              <span
                class="hidden xl:inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-medium bg-primary-50 text-primary-700 border border-primary-200 shrink-0"
              >
                Super Admin
              </span>
            {/if}

            <!-- Header Actions -->
            <div class="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onclick={toggleFullscreen}
              class="hidden md:flex h-9 w-9 items-center justify-center rounded-lg border border-gray-200/80 bg-[#f9fafb] text-gray-500 shadow-card transition-colors hover:border-primary-300 hover:bg-primary-50 hover:text-primary-600"
              aria-label="Layar penuh"
              title="Layar penuh"
            >
              <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                <path stroke-linecap="round" stroke-linejoin="round" d="M3.75 3.75v4.5m0-4.5h4.5m-4.5 0L9 9M3.75 20.25v-4.5m0 4.5h4.5m-4.5 0L9 15M20.25 3.75h-4.5m4.5 0v4.5m0-4.5L15 9m5.25 11.25h-4.5m4.5 0v-4.5m0 4.5L15 15" />
              </svg>
            </button>

            <!-- Notifications / Quick Shortcuts -->
            <div class="relative">
              <button
                type="button"
                class="relative flex h-9 w-9 items-center justify-center rounded-lg border border-gray-200/80 bg-[#f9fafb] text-gray-500 shadow-card transition-colors hover:border-primary-300 hover:bg-primary-50 hover:text-primary-600"
                onclick={() =>
                  (activeDropdown = activeDropdown === "notifications" ? null : "notifications")}
                aria-label="Pintasan layanan"
              >
                <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.85">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M14.857 17.082a23.848 23.848 0 0 0 5.454-1.31A8.967 8.967 0 0 1 18 9.75V9A6 6 0 0 0 6 9v.75a8.967 8.967 0 0 1-2.312 6.022c1.733.64 3.56 1.085 5.455 1.31m5.714 0a24.255 24.255 0 0 1-5.714 0m5.714 0a3 3 0 1 1-5.714 0" />
                </svg>
                <span class="absolute right-2 top-2 h-2 w-2 rounded-full border-2 border-white bg-emerald-500"></span>
              </button>

              {#if activeDropdown === "notifications"}
                <button
                  type="button"
                  class="fixed inset-0 z-40"
                  onclick={() => (activeDropdown = null)}
                  aria-label="Tutup panel"
                ></button>
                <div class="absolute right-0 top-full z-50 mt-2 w-64 rounded-xl border border-gray-200 bg-white p-2 shadow-dropdown">
                  <p class="px-2.5 py-1.5 text-2xs font-semibold uppercase tracking-wider text-gray-400">
                    Akses Unit Cepat
                  </p>
                  <div class="space-y-0.5">
                    {#each visibleNavSections.flatMap((s) => s.items).slice(0, 6) as shortcut}
                      <a
                        href={appPath(shortcut.href)}
                        onclick={() => (activeDropdown = null)}
                        class="flex items-center justify-between rounded-lg px-2.5 py-2 text-xs font-medium text-gray-700 hover:bg-primary-50 hover:text-primary-700 transition-colors"
                      >
                        <span>{shortcut.label}</span>
                        <span class="text-gray-400">&rarr;</span>
                      </a>
                    {/each}
                  </div>
                </div>
              {/if}
            </div>

            <!-- User Menu (DropX Style) -->
            <div class="relative">
              <button
                type="button"
                class="flex h-9 items-center gap-2 rounded-xl border border-gray-200/80 bg-[#f9fafb] px-1.5 shadow-card transition-colors hover:border-primary-300 hover:bg-primary-50/60 sm:px-2.5"
                onclick={() =>
                  (activeDropdown = activeDropdown === "profile" ? null : "profile")}
                aria-label="Menu pengguna"
              >
                <span class="flex h-7 w-7 items-center justify-center rounded-lg bg-gradient-to-br from-primary-600 to-emerald-500 text-2xs font-bold text-white">
                  {userInitials}
                </span>
                <span class="hidden text-left md:block">
                  <span class="block text-xs font-semibold leading-none text-gray-800 max-w-[140px] truncate">
                    {profile?.full_name || user?.email || "User"}
                  </span>
                  <span class="mt-0.5 flex items-center gap-1 text-2xs text-gray-500">
                    <span class="w-1.5 h-1.5 rounded-full bg-emerald-500"></span>
                    {roleLabel}
                  </span>
                </span>
                <svg class="hidden h-3.5 w-3.5 text-gray-400 sm:block" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="m19.5 8.25-7.5 7.5-7.5-7.5" />
                </svg>
              </button>

              {#if activeDropdown === "profile"}
                <button
                  type="button"
                  class="fixed inset-0 z-40"
                  onclick={() => (activeDropdown = null)}
                  aria-label="Tutup menu pengguna"
                ></button>
                <div class="absolute right-0 top-full z-50 mt-2 w-60 rounded-xl border border-gray-200 bg-white p-1.5 shadow-dropdown">
                  <div class="border-b border-gray-100 px-2.5 pb-2.5 pt-1.5">
                    <p class="truncate text-sm font-semibold text-gray-900">
                      {profile?.full_name || "User"}
                    </p>
                    <p class="truncate text-xs text-gray-500">{user?.email}</p>
                    <p class="mt-1 truncate text-2xs font-medium text-emerald-700">{puskesmasName}</p>
                  </div>
                  <div class="pt-1">
                    <button
                      type="button"
                      class="flex items-center gap-2.5 w-full rounded-md px-2.5 py-2 text-sm text-red-600 hover:bg-red-50 transition-colors"
                      onclick={() => {
                        activeDropdown = null;
                        handleLogout();
                      }}
                    >
                      <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.75">
                        <path stroke-linecap="round" stroke-linejoin="round" d="M8.25 9V5.25A2.25 2.25 0 0 1 10.5 3h6a2.25 2.25 0 0 1 2.25 2.25v13.5A2.25 2.25 0 0 1 16.5 21h-6a2.25 2.25 0 0 1-2.25-2.25V15m-3 0-3-3m0 0 3-3m-3 3H15" />
                      </svg>
                      Keluar
                    </button>
                  </div>
                </div>
              {/if}
            </div>
          </div>
          </div>
        </div>
      </header>

      <!-- Scrollable Page Body + Footer -->
      <main class="flex-1 overflow-y-auto overflow-x-hidden p-4 sm:p-5 lg:p-6 print:p-0 print:overflow-visible">
        <div class="flex min-h-full flex-col">
          <div class="flex-1">
            {#if canAccessCurrentRoute}
              {@render children()}
            {:else}
              <div class="card max-w-lg mx-auto mt-12 text-center py-10 space-y-4">
                <h2 class="text-xl font-bold text-gray-900">Akses Terbatas</h2>
                <p class="text-sm text-gray-500">
                  Role <span class="font-semibold text-gray-700">{roleLabel}</span> tidak memiliki akses ke halaman ini.
                </p>
                <a href={appPath("/")} class="btn-primary inline-flex">
                  Kembali ke Dashboard
                </a>
              </div>
            {/if}
          </div>

          <footer class="print:hidden mt-8 flex flex-col gap-2 border-t border-gray-200/80 pt-4 text-xs text-gray-400 sm:flex-row sm:items-center sm:justify-between">
            <span>&copy; {new Date().getFullYear()} SMARTHEALTH &mdash; Sistem Informasi Manajemen Puskesmas</span>
            <span class="text-gray-500 font-medium">{puskesmasName}</span>
          </footer>
        </div>
      </main>
    </div>
  </div>
{/if}

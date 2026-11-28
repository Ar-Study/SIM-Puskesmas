<script>
  import { onMount } from 'svelte';
  import { base } from '$app/paths';
  import { supabase } from '$lib/supabase';
  import {
    getCurrentUser,
    isSuperAdmin,
    isAdmin,
    createTenantUser,
    updateTenantUser,
    seedDefaultPuskesmasClinics,
    seedDefaultPuskesmasTariffs
  } from '$lib/auth';
  import {
    ROLES,
    PUSKESMAS_ROLES,
    DRUG_CATEGORIES,
    DRUG_FUNDING_SOURCES,
    DOSAGE_FORMS,
    TARIFF_TYPES
  } from '$lib/utils/constants';
  import { formatDate } from '$lib/utils/helpers';
  import PasswordInput from '$lib/components/PasswordInput.svelte';

  let currentProfile = $state(null);
  let authReady = $state(false);
  let activeTab = $state('poli');
  let selectedPuskesmasFilter = $state('');
  let loading = $state(true);
  let showModal = $state(false);
  let modalMode = $state('add');
  let editItem = $state(null);
  let saving = $state(false);
  let feedbackMsg = $state('');
  let errorMsg = $state('');

  let puskesmasList = $state([]);
  let clinics = $state([]);
  let employees = $state([]);
  let patients = $state([]);
  let drugs = $state([]);
  let drugCatalogs = $state([]);
  let tariffs = $state([]);
  let tariffCatalogs = $state([]);
  let diagnoses = $state([]);
  let profiles = $state([]);

  let form = $state({});
  let showCatalogImportModal = $state(false);
  let catalogSearch = $state('');
  let importForm = $state({
    catalog_id: '',
    puskesmas_id: '',
    buy_price: 0,
    sell_price: 0,
    initial_stock: 0,
    min_stock: 10,
    funding_source: 'BLUD',
    batch_number: '',
    expiry_date: ''
  });

  let showTariffImportModal = $state(false);
  let tariffCatalogSearch = $state('');
  let tariffImportForm = $state({
    catalog_id: '',
    puskesmas_id: '',
    price: 0,
    clinic_id: ''
  });

  const superAdmin = $derived(isSuperAdmin(currentProfile));
  const adminUser = $derived(isAdmin(currentProfile));
  const availableRoles = $derived(superAdmin ? ROLES : PUSKESMAS_ROLES);

  const tabs = $derived([
    ...(superAdmin ? [{ id: 'puskesmas', label: 'Puskesmas' }] : []),
    { id: 'poli', label: 'Poli' },
    { id: 'dokter', label: 'Dokter/Staff' },
    { id: 'pasien', label: 'Pasien' },
    { id: 'obat', label: 'Obat Puskesmas' },
    { id: 'katalog_obat', label: 'Katalog Obat (Global)' },
    { id: 'tarif', label: 'Tarif Puskesmas' },
    { id: 'katalog_tarif', label: 'Katalog Tarif (Global)' },
    { id: 'diagnosis', label: 'Diagnosis (Global)' },
    { id: 'user', label: 'User / Akun' }
  ]);

  const filteredTariffCatalogs = $derived(
    tariffCatalogs.filter((c) => {
      if (!tariffCatalogSearch.trim()) return true;
      const q = tariffCatalogSearch.trim().toLowerCase();
      return (
        c.name?.toLowerCase().includes(q) ||
        c.category?.toLowerCase().includes(q) ||
        c.code?.toLowerCase().includes(q) ||
        c.default_clinic_name?.toLowerCase().includes(q)
      );
    })
  );

  const tariffImportClinics = $derived(
    superAdmin && tariffImportForm.puskesmas_id
      ? clinics.filter((c) => c.puskesmas_id === tariffImportForm.puskesmas_id)
      : filteredClinics
  );

  const filteredCatalogs = $derived(
    drugCatalogs.filter((c) => {
      if (!catalogSearch.trim()) return true;
      const q = catalogSearch.trim().toLowerCase();
      return (
        c.name?.toLowerCase().includes(q) ||
        c.generic_name?.toLowerCase().includes(q) ||
        c.category?.toLowerCase().includes(q) ||
        c.kfa_code?.toLowerCase().includes(q)
      );
    })
  );

  const activatedCatalogIds = $derived(
    new Set(
      drugs
        .filter((d) => !superAdmin || !importForm.puskesmas_id || d.puskesmas_id === importForm.puskesmas_id)
        .map((d) => d.catalog_id)
        .filter(Boolean)
    )
  );

  const puskesmasMap = $derived(
    Object.fromEntries(puskesmasList.map((p) => [p.puskesmas_id, p.name]))
  );

  function filterByPuskesmas(list) {
    if (!superAdmin || !selectedPuskesmasFilter) return list;
    return list.filter((item) => item.puskesmas_id === selectedPuskesmasFilter);
  }

  const filteredClinics = $derived(filterByPuskesmas(clinics));
  const filteredEmployees = $derived(filterByPuskesmas(employees));
  const filteredPatients = $derived(filterByPuskesmas(patients));
  const filteredDrugs = $derived(filterByPuskesmas(drugs));
  const filteredTariffs = $derived(filterByPuskesmas(tariffs));
  const filteredProfiles = $derived(filterByPuskesmas(profiles));

  const modalClinics = $derived(
    superAdmin && form.puskesmas_id
      ? clinics.filter((c) => c.puskesmas_id === form.puskesmas_id)
      : filteredClinics
  );

  function getPuskesmasName(id) {
    if (!id) return '-';
    return puskesmasMap[id] || id;
  }

  async function copyApmLink(pkm) {
    const key = pkm?.code || pkm?.puskesmas_id;
    if (!key) return;
    const url = `${window.location.origin}${base}/apm?pkm=${encodeURIComponent(key)}`;
    try {
      await navigator.clipboard.writeText(url);
      feedbackMsg = `Link APM untuk ${pkm.name || key} tersalin: ${url}`;
    } catch {
      feedbackMsg = `Link APM: ${url}`;
    }
  }

  async function loadData() {
    loading = true;
    errorMsg = '';
    try {
      const [pkmRes, cRes, eRes, pRes, dRes, dcRes, tRes, tcRes, dxRes, uRes] = await Promise.all([
        supabase.from('puskesmas').select('*').order('name'),
        supabase.from('clinics').select('*').order('name'),
        supabase.from('employees').select('*').order('full_name'),
        supabase.from('patients').select('*').order('full_name').limit(100),
        supabase.from('drugs').select('*').order('name'),
        supabase.from('drug_catalogs').select('*').order('name'),
        supabase.from('tariffs').select('*, clinics(name)').order('category'),
        supabase.from('tariff_catalogs').select('*').order('category').order('name'),
        supabase.from('diagnoses').select('*').order('code'),
        supabase.from('profiles').select('*').order('full_name')
      ]);

      puskesmasList = pkmRes.data || [];
      clinics = cRes.data || [];
      employees = eRes.data || [];
      patients = pRes.data || [];
      drugs = dRes.data || [];
      drugCatalogs = dcRes.data || [];
      tariffs = tRes.data || [];
      tariffCatalogs = tcRes.data || [];
      diagnoses = dxRes.data || [];
      profiles = uRes.data || [];
    } catch (e) {
      console.error('Gagal memuat data:', e);
      errorMsg = 'Gagal memuat data master: ' + e.message;
    } finally {
      loading = false;
    }
  }

  function getDefaultPuskesmasId() {
    if (superAdmin) {
      return selectedPuskesmasFilter || puskesmasList[0]?.puskesmas_id || 'PKM-DEFAULT';
    }
    return currentProfile?.puskesmas_id || 'PKM-DEFAULT';
  }

  function openAdd() {
    modalMode = 'add';
    editItem = null;
    errorMsg = '';
    form = getDefaultForm();
    showModal = true;
  }

  function openEdit(item) {
    modalMode = 'edit';
    editItem = item;
    errorMsg = '';
    form = { ...item };
    if (activeTab === 'tarif') {
      form.clinic_id = item.clinic_id || '';
    }
    if (activeTab === 'user') {
      form.puskesmas_id = item.puskesmas_id || '';
      form.phone = item.phone || '';
    }
    showModal = true;
  }

  function getDefaultForm() {
    const defaultPkm = getDefaultPuskesmasId();
    switch (activeTab) {
      case 'puskesmas':
        return {
          code: '',
          name: '',
          address: '',
          district: '',
          city: '',
          province: '',
          phone: '',
          email: '',
          head_of_puskesmas: '',
          is_active: true,
          seed_default_clinics: true,
          create_admin: true,
          admin_full_name: '',
          admin_email: '',
          admin_password: ''
        };
      case 'poli':
        return {
          puskesmas_id: defaultPkm,
          name: '',
          description: '',
          queue_prefix: 'A',
          max_queue_daily: 50,
          kd_poli_bpjs: '',
          kode_antrean: ''
        };
      case 'dokter':
        return {
          puskesmas_id: defaultPkm,
          full_name: '',
          role: 'dokter',
          gender: 'L',
          phone: '',
          email: '',
          specialization: '',
          str_number: ''
        };
      case 'obat':
        return {
          puskesmas_id: defaultPkm,
          name: '',
          generic_name: '',
          category: 'Lainnya',
          unit: 'tablet',
          buy_price: 0,
          sell_price: 0,
          stock: 0,
          min_stock: 10,
          expiry_date: '',
          manufacturer: '',
          funding_source: 'BLUD',
          is_active: true
        };
      case 'katalog_obat':
        return {
          kfa_code: '',
          name: '',
          generic_name: '',
          category: 'Lainnya',
          dosage_form: 'Tablet',
          strength: '',
          unit: 'tablet',
          manufacturer: '',
          is_fornas: true,
          is_active: true
        };
      case 'tarif':
        return {
          puskesmas_id: defaultPkm,
          category: 'Konsultasi',
          name: '',
          description: '',
          price: 0,
          clinic_id: ''
        };
      case 'katalog_tarif':
        return {
          code: '',
          category: 'Konsultasi',
          name: '',
          description: '',
          default_price: 0,
          default_clinic_name: '',
          is_active: true
        };
      case 'diagnosis':
        return { code: '', name: '', description: '', category: '' };
      case 'user':
        return {
          full_name: '',
          email: '',
          password: '',
          phone: '',
          role: superAdmin ? 'admin' : 'registrasi',
          puskesmas_id: defaultPkm,
          is_active: true
        };
      default:
        return {};
    }
  }

  function buildCleanPayload(tab, rawForm) {
    const payload = { ...rawForm };
    delete payload.clinics;
    delete payload.puskesmas;

    if (tab === 'tarif') {
      payload.clinic_id = payload.clinic_id || null;
    }
    if (tab === 'obat') {
      payload.expiry_date = payload.expiry_date || null;
      payload.funding_source = payload.funding_source || 'BLUD';
    }
    if (tab === 'katalog_obat') {
      payload.kfa_code = payload.kfa_code?.trim() || null;
      delete payload.puskesmas_id;
    }
    if (tab === 'katalog_tarif') {
      payload.code = payload.code?.trim() || null;
      payload.default_clinic_name = payload.default_clinic_name?.trim() || null;
      delete payload.puskesmas_id;
    }
    if (!superAdmin && tab !== 'diagnosis' && tab !== 'puskesmas' && tab !== 'katalog_obat' && tab !== 'katalog_tarif') {
      payload.puskesmas_id = currentProfile?.puskesmas_id;
    }
    return payload;
  }

  function openTariffImport(catalogItem = null) {
    errorMsg = '';
    const targetPkm = getDefaultPuskesmasId();
    const matchedClinic = catalogItem?.default_clinic_name
      ? clinics.find(
          (c) =>
            c.puskesmas_id === targetPkm &&
            c.name?.toLowerCase().trim() === catalogItem.default_clinic_name.toLowerCase().trim()
        )
      : null;

    tariffImportForm = {
      catalog_id: catalogItem?.catalog_id || '',
      puskesmas_id: targetPkm,
      price: catalogItem?.default_price ?? 0,
      clinic_id: matchedClinic?.clinic_id || ''
    };
    showTariffImportModal = true;
  }

  function onTariffCatalogSelect() {
    const cat = tariffCatalogs.find((c) => c.catalog_id === tariffImportForm.catalog_id);
    if (!cat) return;
    tariffImportForm.price = cat.default_price ?? 0;
    const matchedClinic = cat.default_clinic_name
      ? tariffImportClinics.find(
          (c) => c.name?.toLowerCase().trim() === cat.default_clinic_name.toLowerCase().trim()
        )
      : null;
    tariffImportForm.clinic_id = matchedClinic?.clinic_id || '';
  }

  async function submitTariffImport() {
    if (!tariffImportForm.catalog_id) {
      errorMsg = 'Pilih tarif dari katalog global terlebih dahulu';
      return;
    }
    saving = true;
    errorMsg = '';
    feedbackMsg = '';
    try {
      const { error } = await supabase.rpc('activate_catalog_tariff', {
        p_catalog_id: tariffImportForm.catalog_id,
        p_price: Number(tariffImportForm.price) || 0,
        p_clinic_id: tariffImportForm.clinic_id || null,
        p_puskesmas_id: superAdmin ? tariffImportForm.puskesmas_id : null
      });
      if (error) throw error;
      showTariffImportModal = false;
      const cat = tariffCatalogs.find((c) => c.catalog_id === tariffImportForm.catalog_id);
      feedbackMsg = `Tarif "${cat?.name || tariffImportForm.catalog_id}" berhasil diaktifkan ke Puskesmas.`;
      await loadData();
    } catch (e) {
      console.error('Gagal mengaktifkan tarif katalog:', e);
      errorMsg = e.message || 'Gagal mengaktifkan tarif dari katalog';
    } finally {
      saving = false;
    }
  }

  async function seedTariffsForCurrent() {
    const targetPkm = getDefaultPuskesmasId();
    if (!targetPkm) return;
    saving = true;
    feedbackMsg = '';
    errorMsg = '';
    try {
      const { data: added, error } = await supabase.rpc('seed_default_puskesmas_tariffs', {
        p_puskesmas_id: targetPkm
      });
      if (error) throw error;
      feedbackMsg = `${added || 0} tarif standar berhasil ditambahkan ke ${getPuskesmasName(targetPkm)}.`;
      await loadData();
    } catch (e) {
      console.error('Gagal seed tarif:', e);
      alert('Gagal menambahkan tarif standar: ' + e.message);
    } finally {
      saving = false;
    }
  }

  function openCatalogImport(catalogItem = null) {
    errorMsg = '';
    catalogSearch = '';
    importForm = {
      catalog_id: catalogItem?.catalog_id || '',
      puskesmas_id: getDefaultPuskesmasId(),
      buy_price: 0,
      sell_price: 0,
      initial_stock: 0,
      min_stock: 10,
      funding_source: 'BLUD',
      batch_number: '',
      expiry_date: ''
    };
    showCatalogImportModal = true;
  }

  async function submitCatalogImport() {
    if (!importForm.catalog_id) {
      errorMsg = 'Pilih obat dari katalog global terlebih dahulu';
      return;
    }
    saving = true;
    errorMsg = '';
    feedbackMsg = '';
    try {
      const { error } = await supabase.rpc('activate_catalog_drug', {
        p_catalog_id: importForm.catalog_id,
        p_buy_price: Number(importForm.buy_price) || 0,
        p_sell_price: Number(importForm.sell_price) || 0,
        p_initial_stock: parseInt(importForm.initial_stock || 0, 10),
        p_min_stock: parseInt(importForm.min_stock || 10, 10),
        p_funding_source: importForm.funding_source || 'BLUD',
        p_expiry_date: importForm.expiry_date || null,
        p_batch_number: importForm.batch_number?.trim() || null,
        p_puskesmas_id: superAdmin ? importForm.puskesmas_id : null
      });
      if (error) throw error;
      showCatalogImportModal = false;
      const cat = drugCatalogs.find((c) => c.catalog_id === importForm.catalog_id);
      feedbackMsg = `Obat "${cat?.name || importForm.catalog_id}" berhasil diaktifkan ke Puskesmas.`;
      await loadData();
    } catch (e) {
      console.error('Gagal mengaktifkan obat katalog:', e);
      errorMsg = e.message || 'Gagal mengaktifkan obat dari katalog';
    } finally {
      saving = false;
    }
  }

  async function saveItem() {
    saving = true;
    errorMsg = '';
    feedbackMsg = '';
    try {
      if (activeTab === 'puskesmas') {
        if (!form.name?.trim()) throw new Error('Nama Puskesmas wajib diisi');

        const pkmPayload = {
          code: form.code?.trim() || null,
          name: form.name.trim(),
          address: form.address?.trim() || null,
          district: form.district?.trim() || null,
          city: form.city?.trim() || null,
          province: form.province?.trim() || null,
          phone: form.phone?.trim() || null,
          email: form.email?.trim() || null,
          head_of_puskesmas: form.head_of_puskesmas?.trim() || null,
          is_active: form.is_active ?? true
        };

        if (modalMode === 'edit') {
          const { error } = await supabase
            .from('puskesmas')
            .update({ ...pkmPayload, updated_at: new Date().toISOString() })
            .eq('puskesmas_id', editItem.puskesmas_id);
          if (error) throw error;
          feedbackMsg = `Data ${pkmPayload.name} berhasil diperbarui.`;
        } else {
          if (form.create_admin) {
            if (!form.admin_email?.trim()) throw new Error('Email Admin Puskesmas wajib diisi');
            if (!form.admin_password || form.admin_password.length < 6) {
              throw new Error('Password Admin Puskesmas minimal 6 karakter');
            }
          }

          const { data: createdPkm, error } = await supabase
            .from('puskesmas')
            .insert(pkmPayload)
            .select()
            .single();
          if (error) throw error;

          if (form.seed_default_clinics) {
            await seedDefaultPuskesmasClinics(createdPkm.puskesmas_id);
            await seedDefaultPuskesmasTariffs(createdPkm.puskesmas_id);
          }

          if (form.create_admin) {
            await createTenantUser({
              email: form.admin_email.trim(),
              password: form.admin_password,
              full_name: form.admin_full_name?.trim() || `Admin ${createdPkm.name}`,
              role: 'admin',
              puskesmas_id: createdPkm.puskesmas_id,
              phone: form.phone?.trim() || null
            });
          }

          feedbackMsg = `Puskesmas "${createdPkm.name}" berhasil dibuat${form.create_admin ? ' beserta akun Adminnya' : ''}.`;
        }

        showModal = false;
        await loadData();
        return;
      }

      if (activeTab === 'user') {
        if (!form.full_name?.trim()) throw new Error('Nama lengkap wajib diisi');

        if (modalMode === 'add') {
          if (!form.email?.trim()) throw new Error('Email wajib diisi');
          if (!form.password || form.password.length < 6) {
            throw new Error('Password minimal 6 karakter');
          }
          const targetPkm = superAdmin
            ? form.role === 'super_admin'
              ? null
              : form.puskesmas_id
            : currentProfile?.puskesmas_id;

          if (form.role !== 'super_admin' && !targetPkm) {
            throw new Error('Puskesmas wajib dipilih');
          }

          await createTenantUser({
            email: form.email.trim(),
            password: form.password,
            full_name: form.full_name.trim(),
            role: form.role,
            puskesmas_id: targetPkm,
            phone: form.phone?.trim() || null
          });
          feedbackMsg = `Akun user "${form.email.trim()}" berhasil dibuat dan langsung dapat login.`;
        } else {
          const targetPkm = superAdmin
            ? form.role === 'super_admin'
              ? null
              : form.puskesmas_id
            : currentProfile?.puskesmas_id;

          await updateTenantUser({
            user_id: editItem.id,
            full_name: form.full_name.trim(),
            role: form.role,
            puskesmas_id: targetPkm,
            phone: form.phone?.trim() || null,
            is_active: form.is_active ?? true
          });
          feedbackMsg = `Akun user "${form.full_name.trim()}" berhasil diperbarui.`;
        }

        showModal = false;
        await loadData();
        return;
      }

      const table =
        activeTab === 'poli'
          ? 'clinics'
          : activeTab === 'dokter'
            ? 'employees'
            : activeTab === 'obat'
              ? 'drugs'
              : activeTab === 'katalog_obat'
                ? 'drug_catalogs'
                : activeTab === 'tarif'
                  ? 'tariffs'
                  : activeTab === 'katalog_tarif'
                    ? 'tariff_catalogs'
                    : activeTab === 'diagnosis'
                      ? 'diagnoses'
                      : null;

      if (!table) return;

      const payload = buildCleanPayload(activeTab, form);
      let result;

      if (modalMode === 'edit') {
        const idField =
          activeTab === 'poli'
            ? 'clinic_id'
            : activeTab === 'dokter'
              ? 'employee_id'
              : activeTab === 'obat'
                ? 'drug_id'
                : activeTab === 'katalog_obat' || activeTab === 'katalog_tarif'
                  ? 'catalog_id'
                  : activeTab === 'tarif'
                    ? 'tariff_id'
                    : activeTab === 'diagnosis'
                      ? 'diagnosis_id'
                      : 'id';
        result = await supabase.from(table).update(payload).eq(idField, editItem[idField]);
      } else {
        result = await supabase.from(table).insert(payload);
      }

      if (result.error) throw result.error;
      showModal = false;
      await loadData();
    } catch (e) {
      console.error('Gagal menyimpan:', e);
      errorMsg = e.message || 'Gagal menyimpan data';
    } finally {
      saving = false;
    }
  }

  async function deleteItem(item) {
    if (!confirm('Yakin ingin menghapus data ini?')) return;
    errorMsg = '';
    try {
      const table =
        activeTab === 'puskesmas'
          ? 'puskesmas'
          : activeTab === 'poli'
            ? 'clinics'
            : activeTab === 'dokter'
              ? 'employees'
              : activeTab === 'obat'
                ? 'drugs'
                : activeTab === 'katalog_obat'
                  ? 'drug_catalogs'
                  : activeTab === 'tarif'
                    ? 'tariffs'
                    : activeTab === 'katalog_tarif'
                      ? 'tariff_catalogs'
                      : activeTab === 'diagnosis'
                        ? 'diagnoses'
                        : null;
      const idField =
        activeTab === 'puskesmas'
          ? 'puskesmas_id'
          : activeTab === 'poli'
            ? 'clinic_id'
            : activeTab === 'dokter'
              ? 'employee_id'
              : activeTab === 'obat'
                ? 'drug_id'
                : activeTab === 'katalog_obat' || activeTab === 'katalog_tarif'
                  ? 'catalog_id'
                  : activeTab === 'tarif'
                    ? 'tariff_id'
                    : activeTab === 'diagnosis'
                      ? 'diagnosis_id'
                      : 'id';

      const { error } = await supabase.from(table).delete().eq(idField, item[idField]);
      if (error) throw error;
      await loadData();
    } catch (e) {
      console.error('Gagal menghapus:', e);
      alert('Gagal menghapus: ' + e.message);
    }
  }

  onMount(async () => {
    const u = await getCurrentUser();
    currentProfile = u?.profile || null;
    if (isSuperAdmin(currentProfile)) {
      activeTab = 'puskesmas';
    }
    authReady = true;
    if (isAdmin(currentProfile)) {
      await loadData();
    } else {
      loading = false;
    }
  });
</script>

<svelte:head>
  <title>Admin - Master Data - SMARTHEALTH</title>
</svelte:head>

{#if !authReady}
  <div class="flex items-center justify-center h-64">
    <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
  </div>
{:else if !adminUser}
  <div class="card max-w-lg mx-auto mt-12 text-center py-10">
    <h2 class="text-xl font-bold text-gray-900">Akses Terbatas</h2>
    <p class="text-sm text-gray-500 mt-2">
      Halaman Master Data & Manajemen Akun hanya dapat diakses oleh Admin Puskesmas atau Super Admin.
    </p>
  </div>
{:else}
  <div class="space-y-6">
    <div class="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
      <div>
        <h1 class="text-2xl font-bold text-gray-900">Master Data & Manajemen Puskesmas</h1>
        <p class="text-sm text-gray-500 mt-1">
          {#if superAdmin}
            Mode Super Admin — Kelola seluruh Puskesmas, akun Admin/Staff, dan data master
          {:else}
            Puskesmas: <span class="font-semibold text-emerald-700">{currentProfile?.puskesmas?.name || currentProfile?.puskesmas_id}</span> (Data terisolasi per Puskesmas)
          {/if}
        </p>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        {#if !superAdmin && currentProfile?.puskesmas}
          <button
            type="button"
            onclick={() => copyApmLink(currentProfile.puskesmas)}
            class="btn-secondary h-9 w-9 p-0"
            title="Salin Link APM"
            aria-label="Salin Link APM"
          >
            <svg class="w-4 h-4 text-emerald-600" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M13.19 8.688a4.5 4.5 0 0 1 1.242 7.244l-4.5 4.5a4.5 4.5 0 0 1-6.364-6.364l1.757-1.757m13.35-.622 1.757-1.757a4.5 4.5 0 0 0-6.364-6.364l-4.5 4.5a4.5 4.5 0 0 0 1.242 7.244" />
            </svg>
          </button>
        {/if}
        {#if superAdmin && !['puskesmas', 'diagnosis', 'katalog_obat', 'katalog_tarif'].includes(activeTab)}
          <label for="pkm-filter" class="text-xs font-medium text-gray-500 whitespace-nowrap">Filter Puskesmas:</label>
          <select
            id="pkm-filter"
            bind:value={selectedPuskesmasFilter}
            class="select-field text-sm py-1.5 min-w-[200px]"
          >
            <option value="">Semua Puskesmas</option>
            {#each puskesmasList as pkm}
              <option value={pkm.puskesmas_id}>{pkm.name}</option>
            {/each}
          </select>
        {/if}
      </div>
    </div>

    {#if feedbackMsg}
      <div class="p-4 bg-emerald-50 border border-emerald-200 rounded-xl flex items-center justify-between text-sm text-emerald-700">
        <span>{feedbackMsg}</span>
        <button onclick={() => (feedbackMsg = '')} class="text-emerald-500 hover:text-emerald-700 font-bold" aria-label="Tutup pesan">✕</button>
      </div>
    {/if}

    {#snippet rowActions(item, { canEdit = true, canDelete = true, extraCopy = false, onImport = null, importTitle = 'Aktifkan ke Puskesmas' } = {})}
      <div class="inline-flex items-center gap-1">
        {#if extraCopy}
          <button
            type="button"
            onclick={() => copyApmLink(item)}
            title="Salin Link APM"
            aria-label="Salin Link APM"
            class="inline-flex h-8 w-8 items-center justify-center rounded-lg text-emerald-600 hover:bg-emerald-50 hover:text-emerald-700 transition-colors"
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.85">
              <path stroke-linecap="round" stroke-linejoin="round" d="M13.19 8.688a4.5 4.5 0 0 1 1.242 7.244l-4.5 4.5a4.5 4.5 0 0 1-6.364-6.364l1.757-1.757m13.35-.622 1.757-1.757a4.5 4.5 0 0 0-6.364-6.364l-4.5 4.5a4.5 4.5 0 0 0 1.242 7.244" />
            </svg>
          </button>
        {/if}
        {#if onImport}
          <button
            type="button"
            onclick={onImport}
            title={importTitle}
            aria-label={importTitle}
            class="inline-flex h-8 w-8 items-center justify-center rounded-lg text-emerald-600 hover:bg-emerald-50 hover:text-emerald-700 transition-colors"
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
            </svg>
          </button>
        {/if}
        {#if canEdit}
          <button
            type="button"
            onclick={() => openEdit(item)}
            title="Edit"
            aria-label="Edit"
            class="inline-flex h-8 w-8 items-center justify-center rounded-lg text-primary-600 hover:bg-primary-50 hover:text-primary-700 transition-colors"
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.85">
              <path stroke-linecap="round" stroke-linejoin="round" d="m16.862 4.487 1.687-1.688a1.875 1.875 0 1 1 2.652 2.652L10.582 16.07a4.5 4.5 0 0 1-1.897 1.13L6 18l.8-2.685a4.5 4.5 0 0 1 1.13-1.897l8.932-8.931Zm0 0L19.5 7.125M18 14v4.75A2.25 2.25 0 0 1 15.75 21H5.25A2.25 2.25 0 0 1 3 18.75V8.25A2.25 2.25 0 0 1 5.25 6H10" />
            </svg>
          </button>
        {/if}
        {#if canDelete}
          <button
            type="button"
            onclick={() => deleteItem(item)}
            title="Hapus"
            aria-label="Hapus"
            class="inline-flex h-8 w-8 items-center justify-center rounded-lg text-red-600 hover:bg-red-50 hover:text-red-700 transition-colors"
          >
            <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.85">
              <path stroke-linecap="round" stroke-linejoin="round" d="m14.74 9-.346 9m-4.788 0L9.26 9m9.968-3.21c.342.052.682.107 1.022.166m-1.022-.165L18.16 19.673a2.25 2.25 0 0 1-2.244 2.077H8.084a2.25 2.25 0 0 1-2.244-2.077L4.772 5.79m14.456 0a48.108 48.108 0 0 0-3.478-.397m-12 .562c.34-.059.68-.114 1.022-.165m0 0a48.11 48.11 0 0 1 3.478-.397m7.5 0v-.916c0-1.18-.91-2.164-2.09-2.201a51.964 51.964 0 0 0-3.32 0c-1.18.037-2.09 1.022-2.09 2.201v.916m7.5 0a48.667 48.667 0 0 0-7.5 0" />
            </svg>
          </button>
        {/if}
      </div>
    {/snippet}

    <div class="card">
      <div class="flex gap-2 mb-6 overflow-x-auto pb-2 border-b border-gray-200">
        {#each tabs as tab}
          <button
            onclick={() => (activeTab = tab.id)}
            class="px-4 py-2 rounded-lg font-medium text-sm whitespace-nowrap transition-colors {activeTab === tab.id ? 'bg-emerald-600 text-white' : 'text-gray-600 hover:bg-gray-100'}"
          >
            {tab.label}
          </button>
        {/each}
      </div>

      {#if loading}
        <div class="flex items-center justify-center h-64">
          <div class="w-8 h-8 border-4 border-emerald-200 border-t-emerald-600 rounded-full animate-spin"></div>
        </div>
      {:else}
        <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
          <div>
            {#if activeTab === 'diagnosis'}
              <span class="inline-flex items-center px-2.5 py-1 rounded-full text-xs font-medium bg-blue-50 text-blue-700 border border-blue-200">
                Data Global (ICD-10) — dipakai bersama oleh seluruh Puskesmas
              </span>
            {:else if activeTab === 'katalog_obat'}
              <span class="inline-flex items-center px-2.5 py-1 rounded-full text-xs font-medium bg-blue-50 text-blue-700 border border-blue-200">
                Katalog Obat Global (DOEN/Fornas/KFA) — referensi standar untuk disalin ke inventori Puskesmas
              </span>
            {:else if activeTab === 'katalog_tarif'}
              <span class="inline-flex items-center px-2.5 py-1 rounded-full text-xs font-medium bg-blue-50 text-blue-700 border border-blue-200">
                Katalog Tarif Global (Perda/Standar) — referensi tindakan &amp; tarif untuk diaktifkan di tiap Puskesmas
              </span>
            {:else if activeTab === 'tarif'}
              <span class="text-xs text-gray-500">
                Nominal tarif dan pemetaan poli terisolasi per Puskesmas (bisa ambil dari Katalog Global atau tambah lokal).
              </span>
            {:else if activeTab === 'obat'}
              <span class="text-xs text-gray-500">
                Stok, sumber dana (APBD/DAK/BLUD), kadaluarsa, dan status obat terisolasi per Puskesmas.
              </span>
            {:else if activeTab === 'user'}
              <span class="text-xs text-gray-500">
                {#if superAdmin}
                  Super Admin dapat membuat akun Admin Puskesmas maupun Staff untuk Puskesmas mana saja.
                {:else}
                  Admin Puskesmas dapat menambahkan akun Staff (Dokter, Perawat, Kasir, dll) khusus untuk puskesmas ini.
                {/if}
              </span>
            {/if}
          </div>

          <div class="flex flex-wrap items-center gap-2">
            {#if activeTab === 'obat'}
              <button
                type="button"
                onclick={() => openCatalogImport()}
                class="btn-secondary h-9 w-9 p-0"
                title="Ambil dari Katalog Global"
                aria-label="Ambil dari Katalog Global"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 0 0 5.25 21h13.5A2.25 2.25 0 0 0 21 18.75V16.5M16.5 12 12 16.5m0 0L7.5 12m4.5 4.5V3" />
                </svg>
              </button>
              <button
                type="button"
                onclick={openAdd}
                class="btn-primary h-9 w-9 p-0"
                title="Tambah Obat Lokal"
                aria-label="Tambah Obat Lokal"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                </svg>
              </button>
            {:else if activeTab === 'tarif'}
              <button
                type="button"
                onclick={seedTariffsForCurrent}
                disabled={saving}
                class="btn-secondary h-9 w-9 p-0"
                title="Isi Tarif Standar"
                aria-label="Isi Tarif Standar"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.9">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M9.813 15.904 9 18.75l-.813-2.846a4.5 4.5 0 0 0-3.09-3.09L2.25 12l2.846-.813a4.5 4.5 0 0 0 3.09-3.09L9 5.25l.813 2.846a4.5 4.5 0 0 0 3.09 3.09L15.75 12l-2.846.813a4.5 4.5 0 0 0-3.09 3.09ZM18.259 8.715 18 9.75l-.259-1.035a3.375 3.375 0 0 0-2.455-2.456L14.25 6l1.036-.259a3.375 3.375 0 0 0 2.455-2.456L18 2.25l.259 1.035a3.375 3.375 0 0 0 2.456 2.456L21.75 6l-1.035.259a3.375 3.375 0 0 0-2.456 2.456Z" />
                </svg>
              </button>
              <button
                type="button"
                onclick={() => openTariffImport()}
                class="btn-secondary h-9 w-9 p-0"
                title="Ambil dari Katalog Global"
                aria-label="Ambil dari Katalog Global"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M3 16.5v2.25A2.25 2.25 0 0 0 5.25 21h13.5A2.25 2.25 0 0 0 21 18.75V16.5M16.5 12 12 16.5m0 0L7.5 12m4.5 4.5V3" />
                </svg>
              </button>
              <button
                type="button"
                onclick={openAdd}
                class="btn-primary h-9 w-9 p-0"
                title="Tambah Tarif Lokal"
                aria-label="Tambah Tarif Lokal"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                </svg>
              </button>
            {:else if activeTab === 'katalog_obat' || activeTab === 'katalog_tarif'}
              {#if superAdmin}
                <button
                  type="button"
                  onclick={openAdd}
                  class="btn-primary h-9 w-9 p-0"
                  title="Tambah {activeTab === 'katalog_obat' ? 'Katalog Obat' : 'Katalog Tarif'}"
                  aria-label="Tambah {activeTab === 'katalog_obat' ? 'Katalog Obat' : 'Katalog Tarif'}"
                >
                  <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                  </svg>
                </button>
              {/if}
            {:else if activeTab !== 'pasien'}
              <button
                type="button"
                onclick={openAdd}
                class="btn-primary h-9 w-9 p-0"
                title="Tambah {activeTab === 'puskesmas' ? 'Puskesmas' : activeTab === 'user' ? 'User / Akun' : 'Baru'}"
                aria-label="Tambah {activeTab === 'puskesmas' ? 'Puskesmas' : activeTab === 'user' ? 'User / Akun' : 'Baru'}"
              >
                <svg class="w-4 h-4" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.2">
                  <path stroke-linecap="round" stroke-linejoin="round" d="M12 4.5v15m7.5-7.5h-15" />
                </svg>
              </button>
            {/if}
          </div>
        </div>

        {#if activeTab === 'puskesmas' && superAdmin}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">ID / Kode</th>
                  <th class="table-header px-4 py-3 text-left">Nama Puskesmas</th>
                  <th class="table-header px-4 py-3 text-left">Wilayah</th>
                  <th class="table-header px-4 py-3 text-left">Kepala Puskesmas</th>
                  <th class="table-header px-4 py-3 text-left">Telepon</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each puskesmasList as pkm}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-mono text-xs">
                      <div class="font-semibold text-gray-900">{pkm.code || '-'}</div>
                      <div class="text-gray-400">{pkm.puskesmas_id}</div>
                    </td>
                    <td class="table-cell font-medium text-gray-900">
                      <div>{pkm.name}</div>
                      {#if pkm.address}
                        <div class="text-xs text-gray-400 truncate max-w-xs">{pkm.address}</div>
                      {/if}
                    </td>
                    <td class="table-cell text-sm text-gray-600">
                      {[pkm.district, pkm.city].filter(Boolean).join(', ') || '-'}
                    </td>
                    <td class="table-cell">{pkm.head_of_puskesmas || '-'}</td>
                    <td class="table-cell">{pkm.phone || '-'}</td>
                    <td class="table-cell">
                      <span class="badge {pkm.is_active ? 'badge-success' : 'badge-gray'}">
                        {pkm.is_active ? 'Aktif' : 'Nonaktif'}
                      </span>
                    </td>
                    <td class="table-cell">
                      {@render rowActions(pkm, { extraCopy: true, canDelete: pkm.puskesmas_id !== 'PKM-DEFAULT' })}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'poli'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">Nama Poli</th>
                  <th class="table-header px-4 py-3 text-left">Deskripsi</th>
                  <th class="table-header px-4 py-3 text-left">Prefix</th>
                  <th class="table-header px-4 py-3 text-left">Max/Hari</th>
                  <th class="table-header px-4 py-3 text-left">Kode BPJS</th>
                  <th class="table-header px-4 py-3 text-left">Kode Antrean</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredClinics as c}
                  <tr class="hover:bg-gray-50">
                    {#if superAdmin}<td class="table-cell text-xs text-emerald-700 font-medium">{getPuskesmasName(c.puskesmas_id)}</td>{/if}
                    <td class="table-cell font-medium">{c.name}</td>
                    <td class="table-cell text-gray-500">{c.description || '-'}</td>
                    <td class="table-cell">{c.queue_prefix}</td>
                    <td class="table-cell">{c.max_queue_daily}</td>
                    <td class="table-cell font-mono text-xs">{c.kd_poli_bpjs || '-'}</td>
                    <td class="table-cell font-mono text-xs">{c.kode_antrean || '-'}</td>
                    <td class="table-cell">{c.is_active ? 'Aktif' : 'Nonaktif'}</td>
                    <td class="table-cell">
                      {@render rowActions(c)}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'dokter'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">ID</th>
                  <th class="table-header px-4 py-3 text-left">Nama</th>
                  <th class="table-header px-4 py-3 text-left">Role</th>
                  <th class="table-header px-4 py-3 text-left">Spesialisasi</th>
                  <th class="table-header px-4 py-3 text-left">Telepon</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredEmployees as e}
                  <tr class="hover:bg-gray-50">
                    {#if superAdmin}<td class="table-cell text-xs text-emerald-700 font-medium">{getPuskesmasName(e.puskesmas_id)}</td>{/if}
                    <td class="table-cell font-mono text-xs">{e.employee_id}</td>
                    <td class="table-cell font-medium">{e.full_name}</td>
                    <td class="table-cell"><span class="badge badge-gray">{ROLES[e.role] || e.role}</span></td>
                    <td class="table-cell">{e.specialization || '-'}</td>
                    <td class="table-cell">{e.phone || '-'}</td>
                    <td class="table-cell">
                      {@render rowActions(e)}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'pasien'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">No RM</th>
                  <th class="table-header px-4 py-3 text-left">Nama</th>
                  <th class="table-header px-4 py-3 text-left">Gender</th>
                  <th class="table-header px-4 py-3 text-left">NIK</th>
                  <th class="table-header px-4 py-3 text-left">Telepon</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredPatients as p}
                  <tr class="hover:bg-gray-50">
                    {#if superAdmin}<td class="table-cell text-xs text-emerald-700 font-medium">{getPuskesmasName(p.puskesmas_id)}</td>{/if}
                    <td class="table-cell font-mono text-xs">{p.no_rm}</td>
                    <td class="table-cell font-medium">{p.full_name}</td>
                    <td class="table-cell">{p.gender === 'L' ? 'Laki-laki' : 'Perempuan'}</td>
                    <td class="table-cell font-mono text-xs">{p.nik || '-'}</td>
                    <td class="table-cell">{p.phone || '-'}</td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'obat'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">Nama Obat</th>
                  <th class="table-header px-4 py-3 text-left">Sumber</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Stok</th>
                  <th class="table-header px-4 py-3 text-left">Kadaluarsa</th>
                  <th class="table-header px-4 py-3 text-left">Harga Jual</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredDrugs as d}
                  <tr class="hover:bg-gray-50">
                    {#if superAdmin}<td class="table-cell text-xs text-emerald-700 font-medium">{getPuskesmasName(d.puskesmas_id)}</td>{/if}
                    <td class="table-cell">
                      <div class="font-medium text-gray-900">{d.name}</div>
                      <div class="text-xs text-gray-400 flex items-center gap-1.5 mt-0.5">
                        <span>{d.generic_name || '-'}</span>
                        {#if d.catalog_id}
                          <span class="px-1.5 py-0.2 rounded bg-blue-50 text-blue-700 text-[10px] font-medium border border-blue-200">Katalog</span>
                        {:else}
                          <span class="px-1.5 py-0.2 rounded bg-gray-100 text-gray-600 text-[10px] font-medium">Lokal</span>
                        {/if}
                      </div>
                    </td>
                    <td class="table-cell"><span class="badge badge-info">{d.funding_source || 'BLUD'}</span></td>
                    <td class="table-cell"><span class="badge badge-gray">{d.category || '-'}</span></td>
                    <td class="table-cell font-medium">{d.stock} {d.unit}</td>
                    <td class="table-cell text-xs text-gray-500">{d.expiry_date ? formatDate(d.expiry_date) : '-'}</td>
                    <td class="table-cell">Rp {d.sell_price?.toLocaleString('id-ID')}</td>
                    <td class="table-cell">
                      <span class="badge {d.is_active ? 'badge-success' : 'badge-gray'}">
                        {d.is_active ? 'Aktif' : 'Nonaktif'}
                      </span>
                    </td>
                    <td class="table-cell">
                      {@render rowActions(d)}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'katalog_obat'}
          <div class="mb-4">
            <input
              type="text"
              bind:value={catalogSearch}
              placeholder="Cari nama obat, generik, kategori, atau kode KFA di katalog global..."
              class="input-field max-w-md"
            />
          </div>
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Kode / KFA</th>
                  <th class="table-header px-4 py-3 text-left">Nama Obat</th>
                  <th class="table-header px-4 py-3 text-left">Generik</th>
                  <th class="table-header px-4 py-3 text-left">Sediaan / Satuan</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Fornas</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredCatalogs as cat}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-mono text-xs text-gray-600">
                      <div>{cat.kfa_code || '-'}</div>
                      <div class="text-[10px] text-gray-400">{cat.catalog_id}</div>
                    </td>
                    <td class="table-cell font-medium">{cat.name}</td>
                    <td class="table-cell text-gray-500">{cat.generic_name || '-'}</td>
                    <td class="table-cell text-xs">{cat.dosage_form || '-'} / {cat.unit}</td>
                    <td class="table-cell"><span class="badge badge-gray">{cat.category || '-'}</span></td>
                    <td class="table-cell">
                      <span class="badge {cat.is_fornas ? 'badge-success' : 'badge-gray'}">
                        {cat.is_fornas ? 'Fornas' : 'Non-Fornas'}
                      </span>
                    </td>
                    <td class="table-cell">
                      {@render rowActions(cat, {
                        onImport: () => openCatalogImport(cat),
                        importTitle: 'Aktifkan ke Puskesmas',
                        canEdit: superAdmin,
                        canDelete: superAdmin
                      })}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'tarif'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Nama</th>
                  <th class="table-header px-4 py-3 text-left">Poli</th>
                  <th class="table-header px-4 py-3 text-left">Harga</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredTariffs as t}
                  <tr class="hover:bg-gray-50">
                    {#if superAdmin}<td class="table-cell text-xs text-emerald-700 font-medium">{getPuskesmasName(t.puskesmas_id)}</td>{/if}
                    <td class="table-cell"><span class="badge badge-gray">{t.category}</span></td>
                    <td class="table-cell">
                      <div class="font-medium text-gray-900">{t.name}</div>
                      <div class="mt-0.5">
                        {#if t.catalog_id}
                          <span class="px-1.5 rounded bg-blue-50 text-blue-700 text-[10px] font-medium border border-blue-200">Katalog</span>
                        {:else}
                          <span class="px-1.5 rounded bg-gray-100 text-gray-600 text-[10px] font-medium">Lokal</span>
                        {/if}
                      </div>
                    </td>
                    <td class="table-cell">{t.clinics?.name || 'Umum'}</td>
                    <td class="table-cell">Rp {t.price?.toLocaleString('id-ID')}</td>
                    <td class="table-cell">
                      {@render rowActions(t)}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'katalog_tarif'}
          <div class="mb-4">
            <input
              type="text"
              bind:value={tariffCatalogSearch}
              placeholder="Cari nama tindakan, kategori, kode, atau poli default..."
              class="input-field max-w-md"
            />
          </div>
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Kode</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Nama Tindakan / Tarif</th>
                  <th class="table-header px-4 py-3 text-left">Poli Default</th>
                  <th class="table-header px-4 py-3 text-left">Tarif Standar</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredTariffCatalogs as tc}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-mono text-xs text-gray-600">
                      <div>{tc.code || '-'}</div>
                      <div class="text-[10px] text-gray-400">{tc.catalog_id}</div>
                    </td>
                    <td class="table-cell"><span class="badge badge-gray">{tc.category}</span></td>
                    <td class="table-cell font-medium">{tc.name}</td>
                    <td class="table-cell text-xs text-gray-600">{tc.default_clinic_name || 'Umum'}</td>
                    <td class="table-cell font-medium">Rp {tc.default_price?.toLocaleString('id-ID')}</td>
                    <td class="table-cell">
                      {@render rowActions(tc, {
                        onImport: () => openTariffImport(tc),
                        importTitle: 'Aktifkan ke Puskesmas',
                        canEdit: superAdmin,
                        canDelete: superAdmin
                      })}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'diagnosis'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Kode</th>
                  <th class="table-header px-4 py-3 text-left">Nama</th>
                  <th class="table-header px-4 py-3 text-left">Kategori</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each diagnoses as d}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-mono text-xs">{d.code}</td>
                    <td class="table-cell font-medium">{d.name}</td>
                    <td class="table-cell">{d.category || '-'}</td>
                    <td class="table-cell">
                      {@render rowActions(d, { canDelete: superAdmin })}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>

        {:else if activeTab === 'user'}
          <div class="overflow-x-auto">
            <table class="w-full">
              <thead>
                <tr>
                  <th class="table-header px-4 py-3 text-left">Nama</th>
                  <th class="table-header px-4 py-3 text-left">Email</th>
                  <th class="table-header px-4 py-3 text-left">Role</th>
                  {#if superAdmin}<th class="table-header px-4 py-3 text-left">Puskesmas</th>{/if}
                  <th class="table-header px-4 py-3 text-left">Telepon</th>
                  <th class="table-header px-4 py-3 text-left">Status</th>
                  <th class="table-header px-4 py-3 text-left">Aksi</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                {#each filteredProfiles as u}
                  <tr class="hover:bg-gray-50">
                    <td class="table-cell font-medium">{u.full_name}</td>
                    <td class="table-cell text-gray-500">{u.email || '-'}</td>
                    <td class="table-cell">
                      <span class="badge {u.role === 'super_admin' ? 'bg-purple-100 text-purple-700' : 'badge-info'}">
                        {ROLES[u.role] || u.role}
                      </span>
                    </td>
                    {#if superAdmin}
                      <td class="table-cell text-xs font-medium text-emerald-700">
                        {u.role === 'super_admin' ? 'Semua Puskesmas' : getPuskesmasName(u.puskesmas_id)}
                      </td>
                    {/if}
                    <td class="table-cell">{u.phone || '-'}</td>
                    <td class="table-cell">
                      <span class="badge {u.is_active ? 'badge-success' : 'badge-gray'}">
                        {u.is_active ? 'Aktif' : 'Nonaktif'}
                      </span>
                    </td>
                    <td class="table-cell">
                      {#if superAdmin || u.role !== 'super_admin'}
                        {@render rowActions(u, { canDelete: false })}
                      {/if}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </div>
        {/if}
      {/if}
    </div>
  </div>
{/if}

{#if showModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showModal = false)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-lg w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200">
        <div class="flex items-center justify-between">
          <h3 class="text-lg font-bold text-gray-900">
            {modalMode === 'add' ? 'Tambah' : 'Edit'} {tabs.find((t) => t.id === activeTab)?.label}
          </h3>
          <button onclick={() => (showModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">
            <svg class="w-5 h-5 text-gray-500" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M6 18L18 6M6 6l12 12" />
            </svg>
          </button>
        </div>
      </div>

      <div class="p-6 space-y-4">
        {#if errorMsg}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-600">
            {errorMsg}
          </div>
        {/if}

        {#if superAdmin && ['poli', 'dokter', 'obat', 'tarif'].includes(activeTab)}
          <div>
            <label class="label">Puskesmas</label>
            <select bind:value={form.puskesmas_id} class="select-field">
              {#each puskesmasList as pkm}
                <option value={pkm.puskesmas_id}>{pkm.name}</option>
              {/each}
            </select>
          </div>
        {/if}

        {#if activeTab === 'puskesmas'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Kode Puskesmas</label><input type="text" bind:value={form.code} class="input-field" placeholder="Contoh: PKM-002" /></div>
            <div><label class="label">Nama Puskesmas *</label><input type="text" bind:value={form.name} class="input-field" placeholder="Puskesmas Melati" /></div>
          </div>
          <div><label class="label">Alamat</label><input type="text" bind:value={form.address} class="input-field" /></div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Kecamatan</label><input type="text" bind:value={form.district} class="input-field" /></div>
            <div><label class="label">Kota / Kabupaten</label><input type="text" bind:value={form.city} class="input-field" /></div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Provinsi</label><input type="text" bind:value={form.province} class="input-field" /></div>
            <div><label class="label">Telepon</label><input type="text" bind:value={form.phone} class="input-field" /></div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Email Puskesmas</label><input type="email" bind:value={form.email} class="input-field" /></div>
            <div><label class="label">Kepala Puskesmas</label><input type="text" bind:value={form.head_of_puskesmas} class="input-field" /></div>
          </div>

          {#if modalMode === 'edit'}
            <label class="flex items-center gap-2 text-sm text-gray-700 pt-1">
              <input type="checkbox" bind:checked={form.is_active} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
              Puskesmas Aktif
            </label>
          {:else}
            <div class="pt-3 border-t border-gray-200 space-y-3">
              <label class="flex items-center gap-2 text-sm text-gray-700">
                <input type="checkbox" bind:checked={form.seed_default_clinics} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
                Isi poli &amp; tarif standar otomatis (Poli Umum, Gigi, KIA, Anak, IGD, Lab, Farmasi + Tarif Standar)
              </label>

              <label class="flex items-center gap-2 text-sm font-medium text-gray-900">
                <input type="checkbox" bind:checked={form.create_admin} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
                Sekaligus buat akun Admin Puskesmas
              </label>

              {#if form.create_admin}
                <div class="p-4 bg-emerald-50/70 border border-emerald-200 rounded-xl space-y-3">
                  <div>
                    <label class="label">Nama Admin Puskesmas</label>
                    <input type="text" bind:value={form.admin_full_name} class="input-field" placeholder="Admin Puskesmas ..." />
                  </div>
                  <div>
                    <label class="label">Email Login Admin *</label>
                    <input type="email" bind:value={form.admin_email} class="input-field" placeholder="admin@puskesmas-baru.go.id" />
                  </div>
                  <div>
                    <label class="label">Password Login Admin * (min. 6 karakter)</label>
                    <PasswordInput bind:value={form.admin_password} />
                  </div>
                </div>
              {/if}
            </div>
          {/if}

        {:else if activeTab === 'user'}
          <div><label class="label">Nama Lengkap *</label><input type="text" bind:value={form.full_name} class="input-field" /></div>
          {#if modalMode === 'add'}
            <div><label class="label">Email Login *</label><input type="email" bind:value={form.email} class="input-field" placeholder="user@puskesmas.go.id" /></div>
            <div><label class="label">Password * (min. 6 karakter)</label><PasswordInput bind:value={form.password} /></div>
          {:else}
            <div><label class="label">Email</label><input type="email" value={form.email || '-'} disabled class="input-field bg-gray-100 text-gray-500" /></div>
          {/if}
          <div>
            <label class="label">Role *</label>
            <select bind:value={form.role} class="select-field">
              {#each Object.entries(availableRoles) as [k, v]}
                <option value={k}>{v}</option>
              {/each}
            </select>
          </div>
          {#if superAdmin && form.role !== 'super_admin'}
            <div>
              <label class="label">Puskesmas *</label>
              <select bind:value={form.puskesmas_id} class="select-field">
                <option value="">-- Pilih Puskesmas --</option>
                {#each puskesmasList as pkm}
                  <option value={pkm.puskesmas_id}>{pkm.name}</option>
                {/each}
              </select>
            </div>
          {/if}
          <div><label class="label">Telepon</label><input type="text" bind:value={form.phone} class="input-field" /></div>
          {#if modalMode === 'edit'}
            <label class="flex items-center gap-2 text-sm text-gray-700 pt-1">
              <input type="checkbox" bind:checked={form.is_active} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
              Akun Aktif
            </label>
          {/if}

        {:else if activeTab === 'poli'}
          <div><label class="label">Nama Poli</label><input type="text" bind:value={form.name} class="input-field" /></div>
          <div><label class="label">Deskripsi</label><input type="text" bind:value={form.description} class="input-field" /></div>
          <div><label class="label">Prefix Antrian</label><input type="text" bind:value={form.queue_prefix} maxlength="2" class="input-field" /></div>
          <div><label class="label">Max/Hari</label><input type="number" bind:value={form.max_queue_daily} class="input-field" /></div>
          <div><label class="label">Kode BPJS</label><input type="text" bind:value={form.kd_poli_bpjs} class="input-field" maxlength="10" placeholder="Contoh: INT, ANA, OBG" /></div>
          <div><label class="label">Kode Antrean BPJS</label><input type="text" bind:value={form.kode_antrean} class="input-field" maxlength="5" placeholder="Contoh: A, B, C" /></div>

        {:else if activeTab === 'dokter'}
          <div><label class="label">Nama Lengkap</label><input type="text" bind:value={form.full_name} class="input-field" /></div>
          <div>
            <label class="label">Role</label>
            <select bind:value={form.role} class="select-field">
              {#each Object.entries(PUSKESMAS_ROLES) as [k, v]}
                <option value={k}>{v}</option>
              {/each}
            </select>
          </div>
          <div>
            <label class="label">Jenis Kelamin</label>
            <select bind:value={form.gender} class="select-field">
              <option value="L">Laki-laki</option>
              <option value="P">Perempuan</option>
            </select>
          </div>
          <div><label class="label">Telepon</label><input type="text" bind:value={form.phone} class="input-field" /></div>
          <div><label class="label">Email</label><input type="email" bind:value={form.email} class="input-field" /></div>
          <div><label class="label">Spesialisasi</label><input type="text" bind:value={form.specialization} class="input-field" /></div>
          <div><label class="label">No. STR</label><input type="text" bind:value={form.str_number} class="input-field" /></div>

        {:else if activeTab === 'obat'}
          <div><label class="label">Nama Obat</label><input type="text" bind:value={form.name} class="input-field" /></div>
          <div><label class="label">Nama Generik</label><input type="text" bind:value={form.generic_name} class="input-field" /></div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label class="label">Kategori</label>
              <select bind:value={form.category} class="select-field">
                {#each DRUG_CATEGORIES as c}<option value={c}>{c}</option>{/each}
              </select>
            </div>
            <div>
              <label class="label">Sumber Anggaran</label>
              <select bind:value={form.funding_source} class="select-field">
                {#each DRUG_FUNDING_SOURCES as fs}<option value={fs.value}>{fs.label}</option>{/each}
              </select>
            </div>
          </div>
          <div><label class="label">Satuan</label><input type="text" bind:value={form.unit} class="input-field" /></div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Harga Beli</label><input type="number" bind:value={form.buy_price} class="input-field" /></div>
            <div><label class="label">Harga Jual</label><input type="number" bind:value={form.sell_price} class="input-field" /></div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Stok</label><input type="number" bind:value={form.stock} class="input-field" /></div>
            <div><label class="label">Min. Stok</label><input type="number" bind:value={form.min_stock} class="input-field" /></div>
          </div>
          <div><label class="label">Tanggal Kadaluarsa</label><input type="date" bind:value={form.expiry_date} class="input-field" /></div>
          <div><label class="label">Produsen</label><input type="text" bind:value={form.manufacturer} class="input-field" /></div>
          {#if modalMode === 'edit'}
            <label class="flex items-center gap-2 text-sm text-gray-700 pt-1">
              <input type="checkbox" bind:checked={form.is_active} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
              Obat Aktif di Puskesmas Ini
            </label>
          {/if}

        {:else if activeTab === 'katalog_obat'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Kode KFA (Opsional)</label><input type="text" bind:value={form.kfa_code} class="input-field" placeholder="Contoh: 93001234" /></div>
            <div><label class="label">Nama Obat *</label><input type="text" bind:value={form.name} class="input-field" placeholder="Paracetamol 500mg" /></div>
          </div>
          <div><label class="label">Nama Generik</label><input type="text" bind:value={form.generic_name} class="input-field" /></div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label class="label">Kategori</label>
              <select bind:value={form.category} class="select-field">
                {#each DRUG_CATEGORIES as c}<option value={c}>{c}</option>{/each}
              </select>
            </div>
            <div>
              <label class="label">Bentuk Sediaan</label>
              <select bind:value={form.dosage_form} class="select-field">
                {#each DOSAGE_FORMS as df}<option value={df}>{df}</option>{/each}
              </select>
            </div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Kekuatan / Dosis</label><input type="text" bind:value={form.strength} class="input-field" placeholder="500mg" /></div>
            <div><label class="label">Satuan Dasar</label><input type="text" bind:value={form.unit} class="input-field" placeholder="tablet" /></div>
          </div>
          <div><label class="label">Produsen Standar</label><input type="text" bind:value={form.manufacturer} class="input-field" /></div>
          <label class="flex items-center gap-2 text-sm text-gray-700 pt-1">
            <input type="checkbox" bind:checked={form.is_fornas} class="rounded border-gray-300 text-emerald-600 focus:ring-emerald-500" />
            Masuk Formularium Nasional (Fornas) / DOEN
          </label>

        {:else if activeTab === 'tarif'}
          <div>
            <label class="label">Kategori</label>
            <select bind:value={form.category} class="select-field">
              {#each TARIFF_TYPES as t}<option value={t}>{t}</option>{/each}
            </select>
          </div>
          <div><label class="label">Nama Tarif</label><input type="text" bind:value={form.name} class="input-field" /></div>
          <div><label class="label">Deskripsi</label><input type="text" bind:value={form.description} class="input-field" /></div>
          <div><label class="label">Harga</label><input type="number" bind:value={form.price} class="input-field" /></div>
          <div>
            <label class="label">Poli</label>
            <select bind:value={form.clinic_id} class="select-field">
              <option value="">Umum</option>
              {#each modalClinics as c}<option value={c.clinic_id}>{c.name}</option>{/each}
            </select>
          </div>

        {:else if activeTab === 'katalog_tarif'}
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Kode Tarif (Opsional)</label><input type="text" bind:value={form.code} class="input-field" placeholder="TRF-022" /></div>
            <div>
              <label class="label">Kategori *</label>
              <select bind:value={form.category} class="select-field">
                {#each TARIFF_TYPES as t}<option value={t}>{t}</option>{/each}
              </select>
            </div>
          </div>
          <div><label class="label">Nama Tindakan / Tarif *</label><input type="text" bind:value={form.name} class="input-field" /></div>
          <div><label class="label">Deskripsi</label><input type="text" bind:value={form.description} class="input-field" /></div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div><label class="label">Tarif Standar (Rp)</label><input type="number" min="0" bind:value={form.default_price} class="input-field" /></div>
            <div><label class="label">Poli Default (Opsional)</label><input type="text" bind:value={form.default_clinic_name} class="input-field" placeholder="Contoh: Poli Gigi" /></div>
          </div>

        {:else if activeTab === 'diagnosis'}
          <div><label class="label">Kode ICD</label><input type="text" bind:value={form.code} class="input-field" /></div>
          <div><label class="label">Nama Diagnosis</label><input type="text" bind:value={form.name} class="input-field" /></div>
          <div><label class="label">Deskripsi</label><input type="text" bind:value={form.description} class="input-field" /></div>
          <div><label class="label">Kategori</label><input type="text" bind:value={form.category} class="input-field" /></div>
        {/if}
      </div>

      <div class="p-6 border-t border-gray-200 flex justify-end gap-3">
        <button onclick={() => (showModal = false)} class="btn-secondary">Batal</button>
        <button onclick={saveItem} disabled={saving} class="btn-primary">
          {saving ? 'Menyimpan...' : 'Simpan'}
        </button>
      </div>
    </div>
  </div>
{/if}

{#if showCatalogImportModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showCatalogImportModal = false)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-lg w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200">
        <div class="flex items-center justify-between">
          <div>
            <h3 class="text-lg font-bold text-gray-900">Aktifkan Obat dari Katalog Global</h3>
            <p class="text-xs text-gray-500 mt-0.5">Menyalin referensi global ke stok operasional Puskesmas</p>
          </div>
          <button onclick={() => (showCatalogImportModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">
            <svg class="w-5 h-5 text-gray-500" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M6 18L18 6M6 6l12 12" />
            </svg>
          </button>
        </div>
      </div>

      <div class="p-6 space-y-4">
        {#if errorMsg}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-600">{errorMsg}</div>
        {/if}

        {#if superAdmin}
          <div>
            <label class="label">Puskesmas Tujuan *</label>
            <select bind:value={importForm.puskesmas_id} class="select-field">
              {#each puskesmasList as pkm}
                <option value={pkm.puskesmas_id}>{pkm.name}</option>
              {/each}
            </select>
          </div>
        {/if}

        <div>
          <label class="label">Pilih Obat dari Katalog Global *</label>
          <select bind:value={importForm.catalog_id} class="select-field">
            <option value="">-- Pilih Obat Katalog --</option>
            {#each drugCatalogs as cat}
              <option value={cat.catalog_id}>
                {cat.name} ({cat.unit}) {activatedCatalogIds.has(cat.catalog_id) ? '✓ Sudah ada (tambah stok)' : ''}
              </option>
            {/each}
          </select>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Sumber Anggaran *</label>
            <select bind:value={importForm.funding_source} class="select-field">
              {#each DRUG_FUNDING_SOURCES as fs}<option value={fs.value}>{fs.label}</option>{/each}
            </select>
          </div>
          <div>
            <label class="label">No. Batch Awal</label>
            <input type="text" bind:value={importForm.batch_number} class="input-field" placeholder="Contoh: B2611A" />
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div><label class="label">Stok Awal</label><input type="number" min="0" bind:value={importForm.initial_stock} class="input-field" /></div>
          <div><label class="label">Min. Stok</label><input type="number" min="0" bind:value={importForm.min_stock} class="input-field" /></div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div><label class="label">Harga Beli</label><input type="number" min="0" bind:value={importForm.buy_price} class="input-field" /></div>
          <div><label class="label">Harga Jual</label><input type="number" min="0" bind:value={importForm.sell_price} class="input-field" /></div>
        </div>

        <div><label class="label">Tanggal Kadaluarsa</label><input type="date" bind:value={importForm.expiry_date} class="input-field" /></div>
      </div>

      <div class="p-6 border-t border-gray-200 flex justify-end gap-3">
        <button onclick={() => (showCatalogImportModal = false)} class="btn-secondary">Batal</button>
        <button onclick={submitCatalogImport} disabled={saving} class="btn-primary">
          {saving ? 'Menyimpan...' : 'Aktifkan ke Puskesmas'}
        </button>
      </div>
    </div>
  </div>
{/if}

{#if showTariffImportModal}
  <div class="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onclick={() => (showTariffImportModal = false)}>
    <div class="bg-white rounded-2xl shadow-xl max-w-lg w-full max-h-[90vh] overflow-y-auto" onclick={(e) => e.stopPropagation()}>
      <div class="p-6 border-b border-gray-200 flex items-center justify-between">
        <div>
          <h3 class="text-lg font-bold text-gray-900">Aktifkan Tarif dari Katalog Global</h3>
          <p class="text-xs text-gray-500 mt-0.5">Menyalin tindakan standar ke tarif aktif Puskesmas</p>
        </div>
        <button onclick={() => (showTariffImportModal = false)} class="p-2 rounded-lg hover:bg-gray-100" aria-label="Tutup">✕</button>
      </div>
      <div class="p-6 space-y-4">
        {#if errorMsg}
          <div class="p-3 bg-red-50 border border-red-200 rounded-lg text-sm text-red-600">{errorMsg}</div>
        {/if}

        {#if superAdmin}
          <div>
            <label class="label">Puskesmas Tujuan *</label>
            <select bind:value={tariffImportForm.puskesmas_id} onchange={onTariffCatalogSelect} class="select-field">
              {#each puskesmasList as pkm}
                <option value={pkm.puskesmas_id}>{pkm.name}</option>
              {/each}
            </select>
          </div>
        {/if}

        <div>
          <label class="label">Pilih Tarif Katalog Global *</label>
          <select bind:value={tariffImportForm.catalog_id} onchange={onTariffCatalogSelect} class="select-field">
            <option value="">-- Pilih Tindakan / Tarif --</option>
            {#each tariffCatalogs as tc}
              <option value={tc.catalog_id}>[{tc.category}] {tc.name} — Rp {tc.default_price?.toLocaleString('id-ID')}</option>
            {/each}
          </select>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <div>
            <label class="label">Harga di Puskesmas (Rp) *</label>
            <input type="number" min="0" bind:value={tariffImportForm.price} class="input-field" />
          </div>
          <div>
            <label class="label">Poli Terkait</label>
            <select bind:value={tariffImportForm.clinic_id} class="select-field">
              <option value="">Umum</option>
              {#each tariffImportClinics as c}
                <option value={c.clinic_id}>{c.name}</option>
              {/each}
            </select>
          </div>
        </div>
      </div>
      <div class="p-6 border-t border-gray-200 flex justify-end gap-3">
        <button onclick={() => (showTariffImportModal = false)} class="btn-secondary">Batal</button>
        <button onclick={submitTariffImport} disabled={saving} class="btn-primary">
          {saving ? 'Menyimpan...' : 'Aktifkan ke Puskesmas'}
        </button>
      </div>
    </div>
  </div>
{/if}

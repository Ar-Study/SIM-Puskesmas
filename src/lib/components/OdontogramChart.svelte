<script>
  import { supabase } from '$lib/supabase';

  let {
    patientId,
    visitId = null,
    profile = null,
    readOnly = false,
    onSaved = () => {}
  } = $props();

  const UPPER_RIGHT = ['18', '17', '16', '15', '14', '13', '12', '11'];
  const UPPER_LEFT = ['21', '22', '23', '24', '25', '26', '27', '28'];
  const LOWER_RIGHT = ['48', '47', '46', '45', '44', '43', '42', '41'];
  const LOWER_LEFT = ['31', '32', '33', '34', '35', '36', '37', '38'];

  const CONDITIONS = [
    { value: 'sehat', label: 'Sehat', badge: 'bg-emerald-50 text-emerald-700 border-emerald-200', cell: 'bg-white border-slate-300 text-slate-700 hover:border-emerald-400' },
    { value: 'karies', label: 'Karies', badge: 'bg-rose-50 text-rose-700 border-rose-200', cell: 'bg-rose-100 border-rose-400 text-rose-800' },
    { value: 'tambal', label: 'Tambal', badge: 'bg-sky-50 text-sky-700 border-sky-200', cell: 'bg-sky-100 border-sky-400 text-sky-800' },
    { value: 'hilang', label: 'Hilang', badge: 'bg-slate-100 text-slate-600 border-slate-300', cell: 'bg-slate-200 border-slate-400 text-slate-500 line-through' },
    { value: 'sisa_akar', label: 'Sisa Akar', badge: 'bg-amber-50 text-amber-800 border-amber-200', cell: 'bg-amber-100 border-amber-400 text-amber-900' },
    { value: 'mahkota', label: 'Mahkota', badge: 'bg-violet-50 text-violet-700 border-violet-200', cell: 'bg-violet-100 border-violet-400 text-violet-800' },
    { value: 'lainnya', label: 'Lainnya', badge: 'bg-orange-50 text-orange-700 border-orange-200', cell: 'bg-orange-100 border-orange-400 text-orange-800' }
  ];

  let records = $state([]);
  let loading = $state(false);
  let saving = $state(false);
  let errorMsg = $state('');
  let selectedTooth = $state(null);
  let pickerCondition = $state('sehat');
  let pickerNotes = $state('');

  const latestByTooth = $derived.by(() => {
    const map = new Map();
    for (const r of records) {
      if (!map.has(r.tooth_code)) {
        map.set(r.tooth_code, r);
      }
    }
    return map;
  });

  function getConditionMeta(cond) {
    return CONDITIONS.find((c) => c.value === cond) || CONDITIONS[0];
  }

  async function loadRecords() {
    if (!patientId) return;
    loading = true;
    errorMsg = '';
    try {
      const { data, error } = await supabase
        .from('patient_odontograms')
        .select('*')
        .eq('patient_id', patientId)
        .order('recorded_at', { ascending: false });
      if (error) throw error;
      records = data || [];
    } catch (e) {
      errorMsg = e?.message || 'Gagal memuat data odontogram';
    } finally {
      loading = false;
    }
  }

  $effect(() => {
    if (patientId) {
      loadRecords();
    }
  });

  function selectTooth(code) {
    if (readOnly) return;
    selectedTooth = code;
    const existing = latestByTooth.get(code);
    pickerCondition = existing?.condition || 'sehat';
    pickerNotes = existing?.notes || '';
    errorMsg = '';
  }

  async function saveTooth() {
    if (!selectedTooth || !patientId) return;
    saving = true;
    errorMsg = '';
    try {
      const payload = {
        patient_id: patientId,
        visit_id: visitId || null,
        tooth_code: selectedTooth,
        condition: pickerCondition,
        notes: pickerNotes.trim() || null,
        recorded_at: new Date().toISOString(),
        created_by: profile?.profilePersisted ? profile.id : null
      };
      if (profile?.puskesmas_id) {
        payload.puskesmas_id = profile.puskesmas_id;
      }
      const { error } = await supabase.from('patient_odontograms').insert(payload);
      if (error) throw error;
      await loadRecords();
      const savedCode = selectedTooth;
      selectedTooth = null;
      pickerNotes = '';
      onSaved(savedCode);
    } catch (e) {
      errorMsg = e?.message || 'Gagal menyimpan kondisi gigi';
    } finally {
      saving = false;
    }
  }
</script>

<div class="bg-white rounded-xl border border-slate-200 p-4 space-y-4">
  <div class="flex flex-wrap items-center justify-between gap-2">
    <div>
      <h3 class="text-sm font-semibold text-slate-800">Odontogram Permanen (FDI 32 Gigi)</h3>
      <p class="text-xs text-slate-500">Klik nomor gigi untuk mencatat kondisi klinis dan catatan.</p>
    </div>
    {#if loading}
      <span class="text-xs text-slate-400">Memuat...</span>
    {/if}
  </div>

  {#if errorMsg}
    <div class="text-xs text-rose-700 bg-rose-50 border border-rose-200 rounded-lg px-3 py-2">
      {errorMsg}
    </div>
  {/if}

  <!-- Legend -->
  <div class="flex flex-wrap gap-1.5">
    {#each CONDITIONS as c}
      <span class="inline-flex items-center px-2 py-0.5 rounded-full text-[11px] font-medium border {c.badge}">
        {c.label}
      </span>
    {/each}
  </div>

  <!-- Upper Jaw -->
  <div class="space-y-1.5">
    <div class="flex items-center justify-between text-[11px] font-medium text-slate-500 px-1">
      <span>Rahang Atas Kanan (18–11)</span>
      <span>Rahang Atas Kiri (21–28)</span>
    </div>
    <div class="grid grid-cols-16 gap-1 overflow-x-auto pb-1" style="grid-template-columns: repeat(16, minmax(2rem, 1fr));">
      {#each [...UPPER_RIGHT, ...UPPER_LEFT] as code, idx}
        {@const rec = latestByTooth.get(code)}
        {@const meta = getConditionMeta(rec?.condition)}
        <button
          type="button"
          onclick={() => selectTooth(code)}
          disabled={readOnly}
          title={rec ? `Gigi ${code}: ${meta.label}${rec.notes ? ' — ' + rec.notes : ''}` : `Gigi ${code}: Sehat`}
          class="flex flex-col items-center justify-center py-2 px-1 rounded-lg border text-xs font-semibold transition {meta.cell} {selectedTooth === code ? 'ring-2 ring-teal-500' : ''} {idx === 7 ? 'mr-1.5' : ''} {readOnly ? 'cursor-default opacity-85' : 'cursor-pointer'}"
        >
          <span>{code}</span>
          <span class="text-[9px] font-normal truncate max-w-full">{rec ? meta.label.slice(0, 4) : '•'}</span>
        </button>
      {/each}
    </div>
  </div>

  <!-- Lower Jaw -->
  <div class="space-y-1.5">
    <div class="grid grid-cols-16 gap-1 overflow-x-auto pb-1" style="grid-template-columns: repeat(16, minmax(2rem, 1fr));">
      {#each [...LOWER_RIGHT, ...LOWER_LEFT] as code, idx}
        {@const rec = latestByTooth.get(code)}
        {@const meta = getConditionMeta(rec?.condition)}
        <button
          type="button"
          onclick={() => selectTooth(code)}
          disabled={readOnly}
          title={rec ? `Gigi ${code}: ${meta.label}${rec.notes ? ' — ' + rec.notes : ''}` : `Gigi ${code}: Sehat`}
          class="flex flex-col items-center justify-center py-2 px-1 rounded-lg border text-xs font-semibold transition {meta.cell} {selectedTooth === code ? 'ring-2 ring-teal-500' : ''} {idx === 7 ? 'mr-1.5' : ''} {readOnly ? 'cursor-default opacity-85' : 'cursor-pointer'}"
        >
          <span>{code}</span>
          <span class="text-[9px] font-normal truncate max-w-full">{rec ? meta.label.slice(0, 4) : '•'}</span>
        </button>
      {/each}
    </div>
    <div class="flex items-center justify-between text-[11px] font-medium text-slate-500 px-1">
      <span>Rahang Bawah Kanan (48–41)</span>
      <span>Rahang Bawah Kiri (31–38)</span>
    </div>
  </div>

  <!-- Quick Condition Picker -->
  {#if selectedTooth && !readOnly}
    <div class="p-3.5 rounded-xl bg-slate-50 border border-slate-200 space-y-3">
      <div class="flex items-center justify-between">
        <span class="text-xs font-semibold text-slate-800">Ubah Kondisi Gigi #{selectedTooth}</span>
        <button
          type="button"
          onclick={() => { selectedTooth = null; }}
          class="text-xs text-slate-500 hover:text-slate-700"
        >
          Tutup
        </button>
      </div>
      <div class="flex flex-wrap gap-1.5">
        {#each CONDITIONS as c}
          <button
            type="button"
            onclick={() => { pickerCondition = c.value; }}
            class="px-2.5 py-1 rounded-lg text-xs font-medium border transition {pickerCondition === c.value ? 'bg-teal-600 text-white border-teal-600' : 'bg-white text-slate-700 border-slate-200 hover:border-teal-400'}"
          >
            {c.label}
          </button>
        {/each}
      </div>
      <div>
        <label class="block text-xs font-medium text-slate-600 mb-1" for="odo-notes">Catatan</label>
        <input
          id="odo-notes"
          type="text"
          bind:value={pickerNotes}
          placeholder="Contoh: Karies profunda oklusal, rencana tumpatan..."
          class="w-full px-3 py-1.5 text-xs rounded-lg border border-slate-300 focus:outline-none focus:ring-2 focus:ring-teal-500"
        />
      </div>
      <div class="flex justify-end gap-2">
        <button
          type="button"
          onclick={() => { selectedTooth = null; }}
          class="px-3 py-1.5 text-xs font-medium text-slate-600 bg-white border border-slate-200 rounded-lg hover:bg-slate-50"
        >
          Batal
        </button>
        <button
          type="button"
          onclick={saveTooth}
          disabled={saving}
          class="px-3 py-1.5 text-xs font-medium text-white bg-teal-600 rounded-lg hover:bg-teal-700 disabled:opacity-50"
        >
          {saving ? 'Menyimpan...' : 'Simpan Gigi'}
        </button>
      </div>
    </div>
  {/if}

  <!-- Recent Tooth Notes Summary -->
  {#if latestByTooth.size > 0}
    <div class="border-t border-slate-100 pt-3">
      <p class="text-xs font-semibold text-slate-700 mb-2">Ringkasan Catatan Gigi ({latestByTooth.size})</p>
      <div class="flex flex-wrap gap-1.5">
        {#each [...latestByTooth.entries()] as [code, rec]}
          {@const meta = getConditionMeta(rec.condition)}
          <span class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-[11px] border {meta.badge}">
            <strong>#{code}</strong> {meta.label}{rec.notes ? `: ${rec.notes}` : ''}
          </span>
        {/each}
      </div>
    </div>
  {/if}
</div>

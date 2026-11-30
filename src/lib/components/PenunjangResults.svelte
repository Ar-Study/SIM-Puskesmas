<script>
  import { formatDateTime, formatCurrency } from '$lib/utils/helpers';

  let {
    labOrders = [],
    radiologyOrders = [],
    showEmpty = false,
    showPrice = false
  } = $props();

  const FLAG_LABELS = {
    high: 'Tinggi',
    low: 'Rendah',
    normal: 'Normal'
  };

  function getStatusLabel(status) {
    if (status === 'completed') return 'Selesai';
    if (status === 'in_progress') return 'Diproses';
    if (status === 'cancelled') return 'Dibatalkan';
    return 'Dipesan';
  }

  function getStatusClass(status) {
    if (status === 'completed') return 'badge-success';
    if (status === 'in_progress') return 'badge-info';
    if (status === 'cancelled') return 'badge-gray';
    return 'badge-warning';
  }
</script>

{#if labOrders.length === 0 && radiologyOrders.length === 0}
  {#if showEmpty}
    <div class="text-center py-8 text-gray-400 border border-dashed border-gray-200 rounded-xl text-sm">
      Belum ada order atau hasil pemeriksaan Laboratorium &amp; Radiologi untuk kunjungan ini.
    </div>
  {/if}
{:else}
  <div class="space-y-6">
    {#if labOrders.length > 0}
      <div>
        <h3 class="text-sm font-semibold text-gray-900 mb-3">Pemeriksaan Laboratorium ({labOrders.length})</h3>
        <div class="space-y-3">
          {#each labOrders as lo}
            <div class="border border-gray-200 rounded-xl p-4 bg-white">
              <div class="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <div class="flex items-center gap-2 flex-wrap">
                    <span class="font-semibold text-gray-900 text-sm">{lo.test_name}</span>
                    {#if lo.category}
                      <span class="badge badge-gray text-[11px]">{lo.category}</span>
                    {/if}
                    <span class="badge {getStatusClass(lo.status)}">{getStatusLabel(lo.status)}</span>
                  </div>
                  <p class="text-xs text-gray-500 mt-1">
                    {formatDateTime(lo.order_date)}
                    {#if showPrice && lo.lab_test_catalog?.price}
                      &bull; Tarif: {formatCurrency(lo.lab_test_catalog.price)}
                    {/if}
                    {#if lo.completed_at}
                      &bull; Selesai: {formatDateTime(lo.completed_at)}
                    {/if}
                  </p>
                </div>
              </div>

              {#if lo.lab_analysis && lo.lab_analysis.length > 0}
                <div class="mt-3 pt-3 border-t border-gray-100 divide-y divide-gray-100">
                  {#each lo.lab_analysis as la}
                    <div class="py-1.5 flex flex-wrap items-center justify-between gap-2 text-xs">
                      <div class="min-w-0">
                        <span class="font-medium text-gray-800">{la.analysis_name || lo.test_name}</span>
                        <span class="text-gray-400 ml-1">(Normal: {la.normal_value || '-'})</span>
                      </div>
                      <div class="flex items-center gap-2">
                        <span class="font-semibold {la.flag === 'high' || la.flag === 'low' ? 'text-red-600' : 'text-gray-900'}">
                          {la.result || '-'} {la.unit || ''}
                        </span>
                        {#if la.flag}
                          <span class="badge {la.flag === 'high' || la.flag === 'low' ? 'badge-danger' : 'badge-success'} text-[10px]">
                            {FLAG_LABELS[la.flag] || la.flag}
                          </span>
                        {/if}
                      </div>
                    </div>
                  {/each}
                </div>
              {:else if lo.status === 'completed'}
                <p class="mt-2 pt-2 border-t border-gray-100 text-xs text-gray-400 italic">
                  Belum ada rincian parameter analisis.
                </p>
              {/if}
            </div>
          {/each}
        </div>
      </div>
    {/if}

    {#if radiologyOrders.length > 0}
      <div>
        <h3 class="text-sm font-semibold text-gray-900 mb-3">Pemeriksaan Radiologi ({radiologyOrders.length})</h3>
        <div class="space-y-3">
          {#each radiologyOrders as ro}
            <div class="border border-gray-200 rounded-xl p-4 bg-white">
              <div class="flex flex-wrap items-start justify-between gap-2">
                <div>
                  <div class="flex items-center gap-2 flex-wrap">
                    <span class="font-semibold text-gray-900 text-sm">{ro.test_name}</span>
                    <span class="badge badge-info text-[11px]">{ro.modality || ro.category || 'X-Ray'}</span>
                    <span class="badge {getStatusClass(ro.status)}">{getStatusLabel(ro.status)}</span>
                  </div>
                  <p class="text-xs text-gray-500 mt-1">
                    {formatDateTime(ro.order_date)}
                    {#if ro.clinical_indication}
                      &bull; Indikasi: {ro.clinical_indication}
                    {/if}
                    {#if showPrice && ro.radiology_test_catalog?.price}
                      &bull; Tarif: {formatCurrency(ro.radiology_test_catalog.price)}
                    {/if}
                  </p>
                </div>
              </div>

              {#if ro.findings || ro.impression}
                <div class="mt-3 pt-3 border-t border-gray-100 text-xs space-y-1">
                  {#if ro.findings}
                    <p class="text-gray-700"><span class="font-semibold">Hasil Bacaan:</span> {ro.findings}</p>
                  {/if}
                  {#if ro.impression}
                    <p class="text-primary-700 font-medium"><span class="font-semibold">Kesan:</span> {ro.impression}</p>
                  {/if}
                </div>
              {:else if ro.status === 'completed'}
                <p class="mt-2 pt-2 border-t border-gray-100 text-xs text-gray-400 italic">
                  Belum ada catatan hasil bacaan radiologi.
                </p>
              {/if}
            </div>
          {/each}
        </div>
      </div>
    {/if}
  </div>
{/if}

<script>
  import { splitQueueNumber } from '$lib/utils/helpers';

  let { queueNumber = '' } = $props();
  const parts = $derived(splitQueueNumber(queueNumber));
</script>

{#if queueNumber}
  <span
    class="inline-flex items-baseline gap-1 px-2 py-0.5 rounded-md bg-emerald-50 border border-emerald-200 font-mono"
    title={`No. Antrian: ${queueNumber}`}
  >
    {#if parts.prefix}
      <span class="text-[10px] text-emerald-600/80 font-medium">{parts.prefix}</span>
    {/if}
    <span class="text-sm font-extrabold text-emerald-800 tracking-wide">{parts.shortNumber}</span>
  </span>
{:else}
  <span class="text-gray-400 text-xs">-</span>
{/if}

const SOUND_PREFERENCE_KEY = 'simpus_queue_sound_enabled';

const QUEUE_TRANSITIONS = Object.freeze({
  waiting: new Set(['called', 'cancelled']),
  called: new Set(['called', 'in_progress', 'cancelled']),
  in_progress: new Set(['completed', 'cancelled']),
  completed: new Set(),
  cancelled: new Set(['waiting'])
});

/**
 * Format an Indonesian TTS announcement string by spelling out the queue number
 * character by character.
 */
export function formatQueueSpeechText(queueNumber, patientName, clinicName) {
  const cleanQueue = String(queueNumber ?? '').trim();
  if (!cleanQueue) return '';

  const spelledQueue = cleanQueue.replace(/\s+/g, '').split('').join(' ');
  const cleanPatient = typeof patientName === 'string' ? patientName.trim() : '';
  const cleanClinic =
    typeof clinicName === 'string' && clinicName.trim() ? clinicName.trim() : 'poli tujuan';

  const patientClause = cleanPatient ? `, atas nama ${cleanPatient}` : '';
  return `Nomor antrian ${spelledQueue}${patientClause}, silakan menuju ke ${cleanClinic}`;
}

/**
 * Check whether transitioning a queue item from `fromStatus` to `toStatus` is allowed.
 */
export function canTransitionQueueStatus(fromStatus, toStatus) {
  const allowed = QUEUE_TRANSITIONS[fromStatus];
  return Boolean(allowed && allowed.has(toStatus));
}

/**
 * Speak a queue announcement via Web Speech API when sound is enabled.
 * Returns true if speech was triggered, false otherwise.
 */
export function speakQueueCall(text, options = {}) {
  const {
    enabled = true,
    speechSynthesis = typeof globalThis !== 'undefined' ? globalThis.speechSynthesis : undefined,
    rate,
    pitch
  } = options;

  if (!enabled || !speechSynthesis || typeof speechSynthesis.speak !== 'function') {
    return false;
  }

  const cleanText = String(text ?? '').trim();
  if (!cleanText) return false;

  if (typeof speechSynthesis.cancel === 'function') {
    speechSynthesis.cancel();
  }

  const UtteranceCtor =
    typeof globalThis !== 'undefined' ? globalThis.SpeechSynthesisUtterance : undefined;
  const utterance = UtteranceCtor ? new UtteranceCtor(cleanText) : { text: cleanText };
  utterance.lang = 'id-ID';
  if (rate !== undefined) utterance.rate = rate;
  if (pitch !== undefined) utterance.pitch = pitch;

  speechSynthesis.speak(utterance);
  return true;
}

function assertValidTransition(queueItem, nextStatus) {
  if (!queueItem || !queueItem.id) {
    throw new Error('Item antrian tidak valid (id diperlukan)');
  }
  const currentStatus = queueItem.status || 'waiting';
  if (!canTransitionQueueStatus(currentStatus, nextStatus)) {
    throw new Error(`Transisi status antrian dari ${currentStatus} ke ${nextStatus} tidak diizinkan`);
  }
}

/**
 * Call or recall a queue number: set queue_numbers.status = 'called' & called_at,
 * and increment patient_visitations.call_times when visit_id is present.
 */
export async function callQueueNumber(supabaseClient, queueItem) {
  if (!supabaseClient) {
    throw new Error('Supabase client diperlukan');
  }
  assertValidTransition(queueItem, 'called');

  const calledAt = new Date().toISOString();
  const { data: updatedQueue, error: queueError } = await supabaseClient
    .from('queue_numbers')
    .update({ status: 'called', called_at: calledAt })
    .eq('id', queueItem.id)
    .select()
    .single();

  if (queueError) throw queueError;

  let nextCallTimes = null;
  if (queueItem.visit_id) {
    const { data: visitData, error: visitSelectError } = await supabaseClient
      .from('patient_visitations')
      .select('call_times')
      .eq('visit_id', queueItem.visit_id)
      .single();

    if (visitSelectError) throw visitSelectError;

    nextCallTimes = (visitData?.call_times ?? 0) + 1;
    const { error: visitUpdateError } = await supabaseClient
      .from('patient_visitations')
      .update({ call_times: nextCallTimes })
      .eq('visit_id', queueItem.visit_id);

    if (visitUpdateError) throw visitUpdateError;
  }

  return { queue: updatedQueue, call_times: nextCallTimes };
}

/**
 * Transition a queue item's status (e.g., to 'in_progress', 'completed', 'cancelled', 'waiting')
 * and set completed_at when transitioning to 'completed'.
 */
export async function updateQueueStatus(supabaseClient, queueItem, nextStatus) {
  if (!supabaseClient) {
    throw new Error('Supabase client diperlukan');
  }
  assertValidTransition(queueItem, nextStatus);

  const payload = { status: nextStatus };
  if (nextStatus === 'called') {
    payload.called_at = new Date().toISOString();
  } else if (nextStatus === 'completed') {
    payload.completed_at = new Date().toISOString();
  } else if (nextStatus === 'waiting') {
    payload.called_at = null;
    payload.completed_at = null;
  }

  const { data, error } = await supabaseClient
    .from('queue_numbers')
    .update(payload)
    .eq('id', queueItem.id)
    .select()
    .single();

  if (error) throw error;
  return data;
}

function resolveStorage(storage) {
  if (storage !== undefined) return storage;
  try {
    return typeof globalThis !== 'undefined' ? globalThis.localStorage : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Read persisted TTS sound preference from localStorage (defaults to true).
 */
export function getSoundPreference(storage) {
  try {
    const store = resolveStorage(storage);
    if (!store || typeof store.getItem !== 'function') return true;
    const raw = store.getItem(SOUND_PREFERENCE_KEY);
    if (raw === null || raw === undefined) return true;
    return raw !== 'false';
  } catch {
    return true;
  }
}

/**
 * Persist TTS sound preference to localStorage safely.
 */
export function setSoundPreference(enabled, storage) {
  const value = Boolean(enabled);
  try {
    const store = resolveStorage(storage);
    if (store && typeof store.setItem === 'function') {
      store.setItem(SOUND_PREFERENCE_KEY, String(value));
    }
  } catch {
    // Ignore storage errors (SSR / private mode / quota)
  }
  return value;
}
